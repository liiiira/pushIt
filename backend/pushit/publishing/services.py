"""Publishing: due targets go to their platforms (docs/BACKEND.md §5, Publishing).

An automatic target moves scheduled -> uploading -> processing -> published, or
failed; an assisted one moves scheduled -> awaitingUser and waits for the
creator. Every move saves the post, so GET posts?updated_since sees it.

Locks: the post, then its targets, as rescheduling and cancelling take them,
so the two never wait on each other in a circle. Nothing is locked while a
platform is called.
"""

import datetime as dt
import uuid
from dataclasses import dataclass

from django.db import transaction
from django.db.models import Max, Q, QuerySet
from django.utils import timezone

from pushit.accounts.renewal import fresh_credentials_for
from pushit.activity.models import ActivityItem, ActivityKind
from pushit.activity.services import notify, record
from pushit.core.alerts import alert_operators
from pushit.core.choices import AccountMode, Platform
from pushit.core.errors import ValidationFailed
from pushit.media import storage
from pushit.platforms.adapter import (
    Credentials,
    PlatformError,
    PublishRequest,
    RemotePost,
    RemoteStatus,
    TikTokOptions,
)
from pushit.platforms.choices import TargetFailureReason, TikTokPrivacy
from pushit.platforms.registry import adapter_for
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.posts.rules import caption_for, copy_for, title_of

# Publish calls per target before a network error fails it.
MAX_ATTEMPTS = 3
# An upload whose worker has said nothing for this long is taken up again
# (asking the platform first). Long enough for a slow upload to finish.
STUCK_AFTER = dt.timedelta(minutes=30)
# Posts the tick takes at once; the rest wait a minute.
BATCH = 100
# Long enough for a platform to fetch the whole video.
VIDEO_LINK_LASTS = dt.timedelta(hours=6)
# A target still scheduled this long after its time is late (spec R4).
LATE_AFTER = dt.timedelta(minutes=5)


@dataclass(frozen=True)
class Retry:
    """Try the publish call again after this long."""

    after: dt.timedelta


def take_due_targets() -> list[uuid.UUID]:
    """Moves the due targets on; returns the automatic ones, now uploading."""
    now = timezone.now()
    due = PostTarget.objects.filter(
        status=TargetStatus.SCHEDULED, scheduled_at__lte=now, post__is_draft=False
    )
    to_publish = []
    with transaction.atomic():
        posts = (
            Post.objects.select_for_update(skip_locked=True)
            .filter(pk__in=due.values("post_id"))
            .order_by("pk")[:BATCH]
        )
        for post in posts:
            targets = (
                due.filter(post=post)
                .select_related("account")
                .select_for_update(of=("self",))
            )
            for target in targets:
                account = target.account
                if account is None:
                    _fail(post, target, TargetFailureReason.SIGN_IN_EXPIRED, now)
                elif account.mode == AccountMode.ASSISTED:
                    _await_creator(post, target)
                else:
                    target.status = TargetStatus.UPLOADING
                    target.attempt_started_at = now
                    target.save(update_fields=["status", "attempt_started_at"])
                    to_publish.append(target.pk)
            post.save(update_fields=["updated_at"])
    return to_publish


def stuck_uploads() -> list[uuid.UUID]:
    """Uploads whose worker went quiet; marked as taken up again."""
    now = timezone.now()
    with transaction.atomic():
        stuck = list(
            PostTarget.objects.select_for_update(skip_locked=True)
            .filter(
                status=TargetStatus.UPLOADING, attempt_started_at__lt=now - STUCK_AFTER
            )
            .values_list("pk", flat=True)
        )
        PostTarget.objects.filter(pk__in=stuck).update(attempt_started_at=now)
    return stuck


def processing_targets() -> list[uuid.UUID]:
    return list(
        PostTarget.objects.filter(status=TargetStatus.PROCESSING).values_list(
            "pk", flat=True
        )
    )


def publish(target_id: uuid.UUID) -> Retry | None:
    """One publish call for an uploading target. Past the first call, the
    platform is asked whether it has the post already, so a lost answer never
    makes a second post."""
    now = timezone.now()
    with transaction.atomic():
        locked = _locked(target_id)
        if locked is None or locked[1].status != TargetStatus.UPLOADING:
            return None
        post, target = locked
        asked_before = target.attempts > 0
        target.attempts += 1
        target.attempt_started_at = now
        target.save(update_fields=["attempts", "attempt_started_at"])
        attempts = target.attempts
        request = _request_for(post, target)
    credentials = _credentials(target)
    if credentials is None:
        _finish(target_id, failure=TargetFailureReason.SIGN_IN_EXPIRED)
        return None
    adapter = adapter_for(Platform(target.platform))
    try:
        remote = (
            adapter.exists(credentials, request.reference) if asked_before else None
        )
        if remote is None:
            remote = adapter.publish(credentials, request)
    except PlatformError as error:
        if error.reason == TargetFailureReason.NETWORK and attempts < MAX_ATTEMPTS:
            return Retry(after=dt.timedelta(minutes=attempts))
        _finish(target_id, failure=TargetFailureReason(error.reason))
        return None
    _finish(target_id, remote=remote)
    return None


def refresh_status(target_id: uuid.UUID) -> None:
    """Asks the platform how a processing post is doing."""
    target = PostTarget.objects.filter(
        pk=target_id, status=TargetStatus.PROCESSING
    ).first()
    if target is None:
        return
    credentials = _credentials(target)
    if credentials is None:
        _finish(target_id, failure=TargetFailureReason.SIGN_IN_EXPIRED)
        return
    try:
        remote = adapter_for(Platform(target.platform)).status(
            credentials, target.remote_id
        )
    except PlatformError as error:
        if error.reason != TargetFailureReason.NETWORK:
            _finish(target_id, failure=TargetFailureReason(error.reason))
        return
    _finish(target_id, remote=remote)


def late_targets() -> QuerySet[PostTarget]:
    """Due more than LATE_AFTER ago and not started (spec R4). Assisted
    targets that reached awaitingUser are waiting for the creator, not late."""
    return PostTarget.objects.filter(
        status=TargetStatus.SCHEDULED,
        scheduled_at__lt=timezone.now() - LATE_AFTER,
        post__is_draft=False,
    ).order_by("scheduled_at")


def alert_late_targets() -> None:
    """Tells the operators about each late target, once a day each. Only ids
    and times: no creator content leaves the server this way."""
    for target in late_targets()[:BATCH]:
        alert_operators(
            "A post has not started",
            f"Target {target.pk} ({target.platform}) of post {target.post_id} "
            f"was due at {target.scheduled_at:%Y-%m-%d %H:%M} UTC.",
            once_key=f"late:{target.pk}",
        )


def _credentials(target: PostTarget) -> Credentials | None:
    """None when the account is gone or its sign-in has ended."""
    if target.account_id is None:
        return None
    try:
        credentials = fresh_credentials_for(target.account_id)
    except ValidationFailed:
        return None
    if credentials.expires_at is not None and credentials.expires_at <= timezone.now():
        return None
    return credentials


def _finish(
    target_id: uuid.UUID,
    *,
    remote: RemotePost | None = None,
    failure: TargetFailureReason | None = None,
) -> None:
    """Saves the platform's answer, or the failure."""
    now = timezone.now()
    with transaction.atomic():
        locked = _locked(target_id)
        if locked is None:
            return
        post, target = locked
        if target.status not in (TargetStatus.UPLOADING, TargetStatus.PROCESSING):
            return
        if failure is not None:
            _fail(post, target, failure, now)
        elif remote is not None and remote.status == RemoteStatus.REMOVED:
            # Gone before it was ever shown: the platform took it down.
            _fail(post, target, TargetFailureReason.REJECTED_BY_PLATFORM, now)
        elif remote is not None:
            target.remote_id = remote.post_id
            target.status = TargetStatus.PROCESSING
            if remote.status == RemoteStatus.PUBLISHED:
                target.status = TargetStatus.PUBLISHED
                target.url = remote.url or ""
                target.published_at = now
            target.save(update_fields=["remote_id", "status", "url", "published_at"])
            _announce_if_done(post, now)
        post.save(update_fields=["updated_at"])


def _fail(
    post: Post, target: PostTarget, reason: TargetFailureReason, now: dt.datetime
) -> None:
    target.status = TargetStatus.FAILED
    target.failure_reason = reason
    target.save(update_fields=["status", "failure_reason"])
    _tell(post, ActivityKind.FAILED, platform=target.platform)
    _announce_if_done(post, now)


def _await_creator(post: Post, target: PostTarget) -> None:
    target.status = TargetStatus.AWAITING_USER
    target.save(update_fields=["status"])
    _tell(post, ActivityKind.ASSISTED_REMINDER, platform=target.platform)


def _announce_if_done(post: Post, now: dt.datetime) -> None:
    """One `published` item once nothing due is still on its way, counting
    the platforms published since the post's last one. A post with times per
    platform gets one for each time."""
    on_the_way = post.targets.filter(
        Q(status__in=(TargetStatus.UPLOADING, TargetStatus.PROCESSING))
        | Q(status=TargetStatus.SCHEDULED, scheduled_at__lte=now)
    )
    if on_the_way.exists():
        return
    last = ActivityItem.objects.filter(
        post_id=post.pk, kind=ActivityKind.PUBLISHED
    ).aggregate(last=Max("occurred_at"))["last"]
    published = post.targets.filter(status=TargetStatus.PUBLISHED)
    if last is not None:
        published = published.filter(published_at__gt=last)
    count = published.count()
    if count:
        _tell(post, ActivityKind.PUBLISHED, platform_count=count)


def _tell(
    post: Post,
    kind: ActivityKind,
    *,
    platform: str = "",
    platform_count: int | None = None,
) -> None:
    """The activity item now; the push once the change is committed."""
    fields = {
        "post_id": post.pk,
        "post_title": title_of(post.caption, post.copies),
        "platform": platform,
        "platform_count": platform_count,
    }
    record(post.user, kind, **fields)
    transaction.on_commit(lambda: notify(post.user, kind, **fields))


def _locked(target_id: uuid.UUID) -> tuple[Post, PostTarget] | None:
    post = (
        Post.objects.select_for_update(of=("self",))
        .filter(targets__pk=target_id)
        .select_related("user")
        .first()
    )
    if post is None:
        return None
    target = PostTarget.objects.select_for_update().get(pk=target_id)
    return post, target


def _request_for(post: Post, target: PostTarget) -> PublishRequest:
    platform = Platform(target.platform)
    copy = copy_for(post.copies, platform) or {}
    title = (
        title_of(post.caption, post.copies)
        if platform == Platform.YOUTUBE
        else copy.get("title") or None
    )
    tiktok = None
    if platform == Platform.TIKTOK and post.tiktok and post.tiktok.get("privacy"):
        options = post.tiktok
        tiktok = TikTokOptions(
            privacy=TikTokPrivacy(options["privacy"]),
            allow_comments=options.get("allow_comments", False),
            allow_duet=options.get("allow_duet", False),
            allow_stitch=options.get("allow_stitch", False),
            is_commercial=options.get("is_commercial", False),
        )
    return PublishRequest(
        reference=str(target.pk),
        video_url=storage.download_url(
            post.video.storage_key, seconds=int(VIDEO_LINK_LASTS.total_seconds())
        ),
        caption=caption_for(post.caption, post.copies, platform),
        title=title,
        cover_at=dt.timedelta(milliseconds=post.cover_at_ms),
        tiktok=tiktok,
    )
