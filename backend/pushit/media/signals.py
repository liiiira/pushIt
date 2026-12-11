"""Deleting a row deletes its file (docs/BACKEND.md §4). Deleting the user too."""

from functools import partial
from typing import Any

from django.db import transaction
from django.db.models.signals import post_delete
from django.dispatch import receiver

from pushit.media.frames import cover_frames, frame_key
from pushit.media.models import Upload, VideoAsset
from pushit.media.tasks import delete_stored


@receiver(post_delete, sender=VideoAsset, dispatch_uid="media-delete-video-file")
def _delete_the_files_of_a_video(instance: VideoAsset, **_: Any) -> None:
    """The video and every frame it may have: of two completes at once, the
    one that lost may have stored a frame that the video does not list."""
    keys = [
        instance.storage_key,
        *(
            frame_key(instance.storage_key, at_ms)
            for at_ms in cover_frames(instance.duration_ms)
        ),
    ]
    for key in keys:
        transaction.on_commit(partial(delete_stored.delay, key))


@receiver(post_delete, sender=Upload, dispatch_uid="media-delete-upload-parts")
def _delete_the_parts_of_an_unfinished_upload(instance: Upload, **_: Any) -> None:
    """The file of a finished upload belongs to its video."""
    if instance.video_id is None:
        key, multipart_id = instance.storage_key, instance.multipart_id
        transaction.on_commit(lambda: delete_stored.delay(key, multipart_id))
