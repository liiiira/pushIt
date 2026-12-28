"""The pipeline: due targets go to their platforms (docs/BACKEND.md §5,
Publishing).

An automatic target moves scheduled -> uploading -> processing -> published, or
failed; an assisted one moves scheduled -> awaitingUser and waits for the
creator. Every move touches the post (Post.touch), so GET posts?updated_since
sees it. Locks are taken as publishing.locks says.
"""

import datetime as dt
import logging
import uuid

from django.db import transaction
from django.db.models import Max, Q
from django.utils import timezone

from pushit.activity.choices import ActivityKind
from pushit.activity.models import ActivityItem
from pushit.core.choices import AccountMode, Platform
from pushit.media import storage
from pushit.platforms.adapter import (
    PlatformError,
    PublishRequest,
    RemotePost,
    TikTokOptions,
)
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.registry import adapter_for
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.posts.rules import caption_for, title_of
from pushit.publishing import locks
from pushit.publishing.calls import (
    MAX_ATTEMPTS,
    Retry,
    after_refusal,
    check_sign_in,
    credentials_of,
)
from pushit.publishing.notices import tell

logger = logging.getLogger(__name__)

# An upload whose worker has said nothing for this long is taken up again
# (asking the platform first; past calls.MAX_ATTEMPTS, only asking). Long
# enough for a slow upload to finish.
STUCK_AFTER = dt.timedelta(minutes=30)
# Posts the tick takes at once; the rest wait a minute.
BATCH = 100
# Long enough for a platform to fetch the whole video.
VIDEO_LINK_LASTS = dt.timedelta(hours=6)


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
            post.touch()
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
        post, target = locks.by_target_id(target_id)
        if post is None or target is None or target.status != TargetStatus.UPLOADING:
            return None
        asked_before = target.attempts > 0
        out_of_attempts = target.attempts >= MAX_ATTEMPTS
        if not out_of_attempts:
            target.attempts += 1
        target.attempt_started_at = now
        target.save(update_fields=["attempts", "attempt_started_at"])
        attempts = target.attempts
        request = _request_for(post, target)
    credentials = credentials_of(target)
    if credentials is None:
        _finish(target_id, failure=TargetFailureReason.SIGN_IN_EXPIRED)
        return None
    try:
        adapter = adapter_for(Platform(target.platform))
        remote = adapter.exists(credentials, request) if asked_before else None
        if remote is None and out_of_attempts:
            # Taken up again after every attempt: its worker died or broke.
            _finish(target_id, failure=TargetFailureReason.UNKNOWN)
            return None
        if remote is None:
            remote = adapter.publish(credentials, request)
    except PlatformError as error:
        logger.warning(
            "Attempt %s to publish target %s (%s) failed: %s, %s",
            attempts,
            target_id,
            target.platform,
            error.reason,
            error,
        )
        if retry := after_refusal(target, credentials, error, attempts):
            return retry
        _finish(target_id, failure=TargetFailureReason(error.reason))
        return None
    _finish(target_id, remote=remote)
    return None


def refresh_status(target_id: uuid.UUID, *, asked_again: bool = False) -> None:
    """Asks the platform how a processing post is doing; once more at once
    when only the access token had ended."""
    target = PostTarget.objects.filter(
        pk=target_id, status=TargetStatus.PROCESSING
    ).first()
    if target is None:
        return
    credentials = credentials_of(target)
    if credentials is None:
        _finish(target_id, failure=TargetFailureReason.SIGN_IN_EXPIRED)
        return
    try:
        remote = adapter_for(Platform(target.platform)).status(
            credentials, target.remote_id
        )
    except PlatformError as error:
        if error.reason == TargetFailureReason.NETWORK:
            return
        if check_sign_in(target, credentials, error) and not asked_again:
            refresh_status(target_id, asked_again=True)
            return
        _finish(target_id, failure=TargetFailureReason(error.reason))
        return
    _finish(target_id, remote=remote)


def _finish(
    target_id: uuid.UUID,
    *,
    remote: RemotePost | None = None,
    failure: TargetFailureReason | None = None,
) -> None:
    """Saves the platform's answer, or the failure."""
    now = timezone.now()
    with transaction.atomic():
        post, target = locks.by_target_id(target_id)
        if post is None or target is None:
            return
        if target.status not in (TargetStatus.UPLOADING, TargetStatus.PROCESSING):
            return
        if failure is not None:
            _fail(post, target, failure, now)
        elif remote is not None and remote.status == RemoteStatus.REMOVED:
            # Gone before it was ever shown: the platform took it down.
            _fail(post, target, TargetFailureReason.REJECTED_BY_PLATFORM, now)
        elif remote is not None:
            if (target.status, target.remote_id) == (
                TargetStatus.PROCESSING,
                remote.post_id,
            ) and remote.status == RemoteStatus.PROCESSING:
                return  # Nothing new: the post stays unchanged for the app.
            target.remote_id = remote.post_id
            target.status = TargetStatus.PROCESSING
            if remote.status == RemoteStatus.PUBLISHED:
                target.status = TargetStatus.PUBLISHED
                target.url = remote.url or ""
                target.published_at = now
            target.save(update_fields=["remote_id", "status", "url", "published_at"])
            _announce_if_done(post, now)
        post.touch()


def _fail(
    post: Post, target: PostTarget, reason: TargetFailureReason, now: dt.datetime
) -> None:
    target.status = TargetStatus.FAILED
    target.failure_reason = reason
    target.save(update_fields=["status", "failure_reason"])
    tell(post, ActivityKind.FAILED, platform=target.platform)
    _announce_if_done(post, now)


def _await_creator(post: Post, target: PostTarget) -> None:
    target.status = TargetStatus.AWAITING_USER
    target.save(update_fields=["status"])
    tell(post, ActivityKind.ASSISTED_REMINDER, platform=target.platform)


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
    # Published by the platform: one the creator confirmed had its own item.
    published = post.targets.filter(status=TargetStatus.PUBLISHED).exclude(remote_id="")
    if last is not None:
        published = published.filter(published_at__gt=last)
    count = published.count()
    if count:
        tell(post, ActivityKind.PUBLISHED, platform_count=count)


def _request_for(post: Post, target: PostTarget) -> PublishRequest:
    platform = Platform(target.platform)
    # Titles are YouTube's; the other platforms take the caption only.
    title = title_of(post.title, post.caption) if platform == Platform.YOUTUBE else None
    settings = post.tiktok
    tiktok = None
    if platform == Platform.TIKTOK and settings and settings.privacy:
        tiktok = TikTokOptions(
            privacy=settings.privacy,
            allow_comments=settings.allow_comments,
            allow_duet=settings.allow_duet,
            allow_stitch=settings.allow_stitch,
            # Kinds left from before the toggle went off do not count.
            your_brand=settings.is_commercial and settings.your_brand,
            branded_content=settings.is_commercial and settings.branded_content,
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
        width=post.video.width,
        height=post.video.height,
        duration=dt.timedelta(milliseconds=post.video.duration_ms),
    )
