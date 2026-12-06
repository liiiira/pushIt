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
from django.db.models import F, Max, Q, QuerySet
from django.utils import timezone

from pushit.accounts.models import ConnectedAccount
from pushit.accounts.renewal import fresh_credentials_for
from pushit.accounts.services import AccountHealth, health_of
from pushit.activity.models import ActivityItem, ActivityKind
from pushit.activity.services import notify, record
from pushit.core.alerts import alert_operators
from pushit.core.choices import AccountMode, Platform
from pushit.core.errors import NotFound, ValidationFailed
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
from pushit.users.models import User

# Publish calls per target. A network error past the last fails the target;
# an upload taken up again past the last only asks the platform for the post.
MAX_ATTEMPTS = 3
# An upload whose worker has said nothing for this long is taken up again
# (asking the platform first). Long enough for a slow upload to finish.
STUCK_AFTER = dt.timedelta(minutes=30)
# Posts the tick takes at once; the rest wait a minute.
BATCH = 100
# Long enough for a platform to fetch the whole video.
VIDEO_LINK_LASTS = dt.timedelta(hours=6)
# Late (spec R4): still scheduled this long after its time; still uploading
# (past every attempt and the last look) or processing, these long after it.
LATE_AFTER = dt.timedelta(minutes=5)
UPLOAD_LATE_AFTER = dt.timedelta(hours=1)
PROCESSING_LATE_AFTER = dt.timedelta(hours=6)
# Late targets one alert lists; it gives the count of all of them.
ALERT_LISTS = 10
# Statistics (spec F12): every few hours in the first week, then daily.
STATS_FIRST_WEEK = dt.timedelta(days=7)
STATS_EARLY_EVERY = dt.timedelta(hours=4)
STATS_LATER_EVERY = dt.timedelta(days=1)
# Targets one hourly run asks about; the rest wait an hour, oldest first.
STATS_BATCH = 500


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
    adapter = adapter_for(Platform(target.platform))
    try:
        remote = (
            adapter.exists(credentials, request.reference) if asked_before else None
        )
        if remote is None and out_of_attempts:
            # Taken up again after every attempt: its worker died or broke.
            _finish(target_id, failure=TargetFailureReason.UNKNOWN)
            return None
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
    credentials = credentials_of(target)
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


def retry(user: User, post_id: uuid.UUID, platform: str) -> None:
    """A failed target goes back to scheduled, now. Its earlier calls count as
    one attempt, so the first call asks the platform before publishing: a post
    it already has is not published again."""
    now = timezone.now()
    with transaction.atomic():
        post, target = _owned_target(user, post_id, platform)
        if target.status != TargetStatus.FAILED:
            raise _refused("status", "notFailed")
        # A disconnected account left the target without one; a reconnected
        # one is a new account.
        account = (
            target.account
            or ConnectedAccount.objects.filter(
                user=user, platform=target.platform
            ).first()
        )
        if account is None or health_of(account, now) == AccountHealth.EXPIRED:
            raise _refused("account", "expired")
        target.account = account
        target.status = TargetStatus.SCHEDULED
        target.scheduled_at = now
        target.failure_reason = ""
        target.attempts = min(target.attempts, 1)
        target.attempt_started_at = None
        target.save(
            update_fields=[
                "account",
                "status",
                "scheduled_at",
                "failure_reason",
                "attempts",
                "attempt_started_at",
            ]
        )
        post.save(update_fields=["updated_at"])


def confirm(user: User, post_id: uuid.UUID, platform: str) -> None:
    """The creator posted it themselves (assisted): published, with no link,
    and an assistedConfirmed item."""
    with transaction.atomic():
        post, target = _owned_target(user, post_id, platform)
        if target.status not in (TargetStatus.AWAITING_USER, TargetStatus.SCHEDULED):
            raise _refused("status", "notWaiting")
        target.status = TargetStatus.PUBLISHED
        target.published_at = timezone.now()
        target.save(update_fields=["status", "published_at"])
        post.save(update_fields=["updated_at"])
        _tell(post, ActivityKind.ASSISTED_CONFIRMED, platform=target.platform)


def snooze(user: User, post_id: uuid.UUID, platform: str, delay: dt.timedelta) -> None:
    """Asks again later: the target is scheduled `delay` from now."""
    with transaction.atomic():
        post, target = _owned_target(user, post_id, platform)
        if target.status not in (TargetStatus.AWAITING_USER, TargetStatus.SCHEDULED):
            raise _refused("status", "notWaiting")
        target.status = TargetStatus.SCHEDULED
        target.scheduled_at = timezone.now() + delay
        target.save(update_fields=["status", "scheduled_at"])
        post.save(update_fields=["updated_at"])


def stats_due() -> list[uuid.UUID]:
    """Targets a platform published whose numbers are due, never-asked and
    oldest first. Left out, as they would never be refreshed and so come
    first every hour: those the creator confirmed (no numbers to fetch), and
    those without an account or whose sign-in has ended."""
    now = timezone.now()
    first_week = Q(published_at__gte=now - STATS_FIRST_WEEK)
    due = (
        Q(stats_refreshed_at__isnull=True)
        | (first_week & Q(stats_refreshed_at__lte=now - STATS_EARLY_EVERY))
        | (~first_week & Q(stats_refreshed_at__lte=now - STATS_LATER_EVERY))
    )
    return list(
        PostTarget.objects.filter(
            due,
            Q(account__sign_in_expires_at__isnull=True)
            | Q(account__sign_in_expires_at__gt=now),
            status=TargetStatus.PUBLISHED,
            account__isnull=False,
        )
        .exclude(remote_id="")
        .order_by(F("stats_refreshed_at").asc(nulls_first=True))
        .values_list("pk", flat=True)[:STATS_BATCH]
    )


def refresh_stats(target_id: uuid.UUID) -> None:
    """Fetches a published target's numbers; one the platform no longer has
    is marked removed (spec F8). A platform that cannot answer, or an account
    whose sign-in has ended, is asked again next time."""
    target = (
        PostTarget.objects.filter(pk=target_id, status=TargetStatus.PUBLISHED)
        .exclude(remote_id="")
        .first()
    )
    if target is None:
        return
    credentials = credentials_of(target)
    if credentials is None:
        return
    adapter = adapter_for(Platform(target.platform))
    try:
        remote = adapter.status(credentials, target.remote_id)
        numbers = (
            None
            if remote.status == RemoteStatus.REMOVED
            else adapter.stats(credentials, target.remote_id)
        )
    except PlatformError:
        return
    with transaction.atomic():
        locked = _locked(target_id)
        if locked is None or locked[1].status != TargetStatus.PUBLISHED:
            return
        post, target = locked
        if numbers is None:
            target.status = TargetStatus.REMOVED
            target.save(update_fields=["status"])
            post.save(update_fields=["updated_at"])
            return
        counts = (numbers.views, numbers.likes, numbers.comments)
        changed = target.stats_refreshed_at is None or counts != (
            target.views,
            target.likes,
            target.comments,
        )
        target.views, target.likes, target.comments = counts
        target.stats_refreshed_at = timezone.now()
        target.save(update_fields=["views", "likes", "comments", "stats_refreshed_at"])
        if changed:
            # Only then does the app need the post again.
            post.save(update_fields=["updated_at"])


def late_targets() -> QuerySet[PostTarget]:
    """Not started, or never finishing, well after their time (spec R4).
    Assisted targets that reached awaitingUser wait for the creator: not late.
    Retrying sets the time again, so it counts from the retry."""
    now = timezone.now()
    return PostTarget.objects.filter(
        Q(status=TargetStatus.SCHEDULED, scheduled_at__lt=now - LATE_AFTER)
        | Q(status=TargetStatus.UPLOADING, scheduled_at__lt=now - UPLOAD_LATE_AFTER)
        | Q(
            status=TargetStatus.PROCESSING,
            scheduled_at__lt=now - PROCESSING_LATE_AFTER,
        ),
        post__is_draft=False,
    ).order_by("scheduled_at")


def alert_late_targets() -> None:
    """One message for all late targets, again only once the oldest has
    changed or a day has passed, so an outage sends one, not hundreds. Only
    ids and times: no creator content leaves the server this way."""
    late = list(late_targets()[:ALERT_LISTS])
    if not late:
        return
    count = late_targets().count()
    lines = [
        f"- target {target.pk} ({target.platform}, {target.status}) of post "
        f"{target.post_id}, due {target.scheduled_at:%Y-%m-%d %H:%M} UTC"
        for target in late
    ]
    if count > len(late):
        lines.append(f"- and {count - len(late)} more")
    alert_operators(
        f"{count} late post target{'' if count == 1 else 's'}",
        "\n".join(lines),
        once_key=f"late:{late[0].pk}",
    )


def credentials_of(target: PostTarget) -> Credentials | None:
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
    # Published by the platform: one the creator confirmed had its own item.
    published = post.targets.filter(status=TargetStatus.PUBLISHED).exclude(remote_id="")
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


def _owned_target(
    user: User, post_id: uuid.UUID, platform: str
) -> tuple[Post, PostTarget]:
    """Locked, post then target. A draft, or a platform the post is not on,
    is not found."""
    post = (
        Post.objects.select_for_update(of=("self",))
        .filter(user=user, pk=post_id, is_draft=False)
        .select_related("user")
        .first()
    )
    target = (
        post.targets.select_for_update().filter(platform=platform).first()
        if post is not None
        else None
    )
    if target is None:
        message = "No such post on this platform."
        raise NotFound(message)
    return post, target


def _refused(field: str, code: str) -> ValidationFailed:
    return ValidationFailed(f"{field}: {code}", fields={field: [code]})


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
