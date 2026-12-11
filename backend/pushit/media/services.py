"""Uploads (docs/API.md §4.5) and the videos they become."""

import datetime as dt
import logging
import uuid
from dataclasses import dataclass

from botocore.exceptions import BotoCoreError, ClientError
from django.db import transaction
from django.db.models import Q, QuerySet
from django.utils import timezone

from pushit.core.errors import NotFound, ValidationFailed
from pushit.core.limits import MAX_VIDEO_SIZE_BYTES
from pushit.media import storage
from pushit.media.frames import cover_frames, cut_frames, frame_key
from pushit.media.models import Upload, VideoAsset
from pushit.media.probe import ProbedVideo, probe
from pushit.users.models import User

logger = logging.getLogger(__name__)

PART_SIZE_BYTES = 8 * 1024 * 1024
UNFINISHED_KEPT_FOR = dt.timedelta(hours=24)
# The longest a signed link may last. The app keeps posts, with their links,
# between fetches.
FRAME_LINK_SECONDS = 7 * 24 * 60 * 60

_PART_URL_SECONDS = 60 * 60
_PROBE_URL_SECONDS = 5 * 60


@dataclass(frozen=True)
class StoredPart:
    number: int
    size_bytes: int


@dataclass(frozen=True)
class PartUrl:
    number: int
    url: str
    expires_at: dt.datetime


def start_upload(user: User, *, file_name: str, size_bytes: int) -> Upload:
    if not 0 < size_bytes <= MAX_VIDEO_SIZE_BYTES:
        message = f"The size must be between 1 and {MAX_VIDEO_SIZE_BYTES} bytes."
        raise ValidationFailed(message, fields={"size_bytes": ["out_of_range"]})
    upload = Upload(user=user, file_name=file_name, size_bytes=size_bytes)
    upload.storage_key = f"videos/{upload.pk}"
    is_mov = file_name.lower().endswith(".mov")
    upload.multipart_id = storage.open_multipart(
        upload.storage_key, "video/quicktime" if is_mov else "video/mp4"
    )
    upload.save()
    return upload


def part_count(upload: Upload) -> int:
    return -(-upload.size_bytes // PART_SIZE_BYTES)


def get_upload(user: User, upload_id: uuid.UUID) -> Upload:
    return _find(Upload.objects.all(), user, upload_id)


def part_urls(user: User, upload_id: uuid.UUID, *, numbers: list[int]) -> list[PartUrl]:
    upload = get_upload(user, upload_id)
    sizes = _part_sizes(upload)
    if not numbers or not sizes.keys() >= set(numbers):
        message = f"Give part numbers between 1 and {len(sizes)}."
        raise ValidationFailed(message, fields={"numbers": ["out_of_range"]})
    expires_at = timezone.now() + dt.timedelta(seconds=_PART_URL_SECONDS)
    return [
        PartUrl(
            number=number,
            url=storage.part_url(
                upload.storage_key,
                upload.multipart_id,
                number=number,
                size=sizes[number],
                seconds=_PART_URL_SECONDS,
            ),
            expires_at=expires_at,
        )
        for number in numbers
    ]


def stored_parts(upload: Upload) -> list[StoredPart]:
    """Storage forgets the parts once they are joined: then it has all of them."""
    if upload.video_id or storage.exists(upload.storage_key):
        sizes = _part_sizes(upload)
        return [StoredPart(number, size) for number, size in sizes.items()]
    parts = storage.list_parts(upload.storage_key, upload.multipart_id)
    return [StoredPart(part["PartNumber"], part["Size"]) for part in parts]


def complete_upload(user: User, upload_id: uuid.UUID) -> VideoAsset:
    """Joins the parts, reads the video and stores its frames. Repeating it
    gives the same video.

    Storage, ffprobe and ffmpeg, which may take a minute, run with no
    transaction open. Of two calls at once, the first to save the video wins
    and the other gives it; a cancel meanwhile wins too: not found.
    """
    upload = _find(Upload.objects.all(), user, upload_id)
    if upload.video_id:
        return upload.video
    try:
        found = _join_and_probe(upload)
    except (ClientError, ValidationFailed):
        # A cancel meanwhile deleted the parts or the file: not found.
        _find(Upload.objects.all(), user, upload_id)
        raise
    frames_ms = _store_frames(upload, found)
    try:
        return _save_video(user, upload_id, found, frames_ms)
    except NotFound:
        _forget_frames(upload, frames_ms)
        raise


def _join_and_probe(upload: Upload) -> ProbedVideo:
    # The file exists already when an earlier call stopped after joining.
    if not storage.exists(upload.storage_key):
        try:
            _join(upload)
        except ClientError:
            # A call at the same time joined them first: storage forgot the parts.
            if not storage.exists(upload.storage_key):
                raise
    return probe(storage.download_url(upload.storage_key, seconds=_PROBE_URL_SECONDS))


def _store_frames(upload: Upload, found: ProbedVideo) -> list[int]:
    """The times of the frames stored. One that storage refuses is left out."""
    url = storage.download_url(upload.storage_key, seconds=_PROBE_URL_SECONDS)
    stored = []
    for at_ms, jpeg in cut_frames(url, cover_frames(found.duration_ms)).items():
        try:
            storage.put(frame_key(upload.storage_key, at_ms), jpeg, "image/jpeg")
        except (BotoCoreError, ClientError):
            logger.warning("Could not store the frame at %d ms.", at_ms, exc_info=True)
        else:
            stored.append(at_ms)
    return stored


def _forget_frames(upload: Upload, frames_ms: list[int]) -> None:
    """No video owns them, so no signal deletes them."""
    for at_ms in frames_ms:
        try:
            storage.delete(frame_key(upload.storage_key, at_ms))
        except (BotoCoreError, ClientError):
            logger.warning("Could not delete the frame at %d ms.", at_ms, exc_info=True)


@transaction.atomic
def _save_video(
    user: User, upload_id: uuid.UUID, found: ProbedVideo, frames_ms: list[int]
) -> VideoAsset:
    upload = _find(_locked(), user, upload_id)
    if upload.video_id:
        return upload.video
    upload.video = VideoAsset.objects.create(
        user=user,
        file_name=upload.file_name,
        duration_ms=found.duration_ms,
        size_bytes=upload.size_bytes,
        width=found.width,
        height=found.height,
        storage_key=upload.storage_key,
        frames_ms=frames_ms,
    )
    upload.save(update_fields=["video"])
    return upload.video


@transaction.atomic
def cancel_upload(user: User, upload_id: uuid.UUID) -> None:
    """Forgets the upload. A finished one leaves its video: a post may use it."""
    _find(_locked(), user, upload_id).delete()


@transaction.atomic
def forget_unfinished_uploads() -> int:
    """Skips the uploads being completed right now; the next run sees them."""
    started_before = timezone.now() - UNFINISHED_KEPT_FOR
    uploads = list(
        Upload.objects.select_for_update(skip_locked=True).filter(
            video=None, created_at__lte=started_before
        )
    )
    for upload in uploads:
        upload.delete()  # one by one, so each one's parts are deleted too
    return len(uploads)


def _join(upload: Upload) -> None:
    parts = storage.list_parts(upload.storage_key, upload.multipart_id)
    if {part["PartNumber"]: part["Size"] for part in parts} != _part_sizes(upload):
        message = "A part is missing, or the stored size differs from size_bytes."
        raise ValidationFailed(message, fields={"parts": ["mismatch"]})
    storage.join_parts(upload.storage_key, upload.multipart_id, parts)


def _part_sizes(upload: Upload) -> dict[int, int]:
    """The size of each part by number. Only the last one is shorter."""
    count = part_count(upload)
    sizes = dict.fromkeys(range(1, count + 1), PART_SIZE_BYTES)
    sizes[count] = upload.size_bytes - PART_SIZE_BYTES * (count - 1)
    return sizes


def _locked() -> QuerySet[Upload]:
    return Upload.objects.select_for_update()


def _find(uploads: QuerySet[Upload], user: User, upload_id: uuid.UUID) -> Upload:
    started_after = timezone.now() - UNFINISHED_KEPT_FOR
    alive = Q(created_at__gt=started_after) | Q(video__isnull=False)
    upload = uploads.filter(alive, user=user, pk=upload_id).first()
    if upload is None:
        message = "No such upload."
        raise NotFound(message)
    return upload
