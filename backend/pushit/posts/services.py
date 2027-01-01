"""Drafts, scheduling, rescheduling and cancelling (docs/API.md §4.6)."""

import datetime as dt
import uuid
from collections.abc import Iterable
from dataclasses import dataclass

from django.db import transaction
from django.db.models import Exists, OuterRef
from django.db.models.deletion import RestrictedError
from django.utils import timezone

from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import health_of
from pushit.billing.services import consume_post, entitlements_for, release_post
from pushit.core.choices import Platform
from pushit.core.errors import NotFound, refused
from pushit.media.models import VideoAsset
from pushit.posts.content import Copy, TikTokSettings
from pushit.posts.models import Post, PostTarget
from pushit.posts.rules import (
    Schedule,
    can_reschedule,
    check_platforms,
    check_schedule,
)
from pushit.posts.selectors import found, get_post
from pushit.users.models import User

KEY_REMEMBERED_FOR = dt.timedelta(hours=24)
# Long enough to finish a post in the composer, or to schedule it again.
UNUSED_VIDEO_KEPT_FOR = dt.timedelta(days=7)


@dataclass(frozen=True)
class Draft:
    """What the composer sends."""

    video_id: uuid.UUID | None
    title: str
    caption: str
    platforms: frozenset[Platform]
    copies: list[Copy]
    cover_at_ms: int
    tiktok: TikTokSettings
    schedule: Schedule | None


@transaction.atomic
def save_draft(
    user: User, draft: Draft, *, draft_id: uuid.UUID | None = None, key: str = ""
) -> Post:
    """Creates a draft, or replaces the one with draft_id. The same key saves
    into the draft it created: the app repeats a first save whose answer was
    lost, with what the creator wrote since."""
    if draft_id is None and key:
        _lock_user(user)
        created = Post.objects.filter(user=user, is_draft=True, idempotency_key=key)
        draft_id = created.values_list("pk", flat=True).first()
    post = (
        Post(user=user, is_draft=True, idempotency_key=key)
        if draft_id is None
        else _locked_draft(user, draft_id)
    )
    _write(post, draft, _video_of(user, draft))
    return get_post(user, post.pk)


@transaction.atomic
def discard_draft(user: User, draft_id: uuid.UUID) -> None:
    _locked_draft(user, draft_id).delete()


@transaction.atomic
def schedule_post(
    user: User, draft: Draft, *, key: str, draft_id: uuid.UUID | None = None
) -> Post:
    """Checks in the order of docs/API.md §4.6. The same key within 24 hours
    gives the first post again, even at the month's limit."""
    _lock_user(user)
    earlier = Post.objects.filter(
        user=user,
        is_draft=False,
        idempotency_key=key,
        created_at__gt=timezone.now() - KEY_REMEMBERED_FOR,
    ).first()
    if earlier is not None:
        # The app may have saved the draft again since the first request.
        _delete_draft(user, draft_id)
        return get_post(user, earlier.pk)

    if draft.schedule is None:
        raise refused("schedule", "missing")
    video = _video_of(user, draft)
    consume_post(user)
    _check_platforms(user, draft, video)
    _check_schedule(draft.schedule, draft.platforms)

    post = Post(user=user, is_draft=False, idempotency_key=key)
    _write(post, draft, video)
    _delete_draft(user, draft_id)
    return get_post(user, post.pk)


@transaction.atomic
def reschedule_post(user: User, post_id: uuid.UUID, schedule: Schedule) -> Post:
    post, targets = _locked_before_publishing(user, post_id)
    _check_schedule(schedule, [Platform(target.platform) for target in targets])
    for target in targets:
        target.scheduled_at = schedule.time_for(Platform(target.platform))
        target.save(update_fields=["scheduled_at"])
    post.touch()
    return get_post(user, post.pk)


@transaction.atomic
def cancel_post(user: User, post_id: uuid.UUID) -> None:
    """Deletes the post and gives one video of the month back."""
    post, _ = _locked_before_publishing(user, post_id)
    post.delete()
    release_post(user)


def delete_post(post: Post) -> None:
    """Deletes a post, and its stored video unless another post or draft
    uses it. Nothing is given back to the month (cancel does that)."""
    video = post.video
    post.delete()
    _delete_if_unused(video)


def delete_unused_videos() -> int:
    """Videos older than 7 days that no post or draft uses."""
    with transaction.atomic():
        videos = VideoAsset.objects.select_for_update(skip_locked=True).filter(
            ~Exists(Post.objects.filter(video=OuterRef("pk"))),
            created_at__lt=timezone.now() - UNUSED_VIDEO_KEPT_FOR,
        )
        return sum(_delete_if_unused(video) for video in videos)


def _delete_if_unused(video: VideoAsset) -> bool:
    try:
        video.delete()
    except RestrictedError:
        # A post took it between the search and the lock.
        return False
    return True


def _write(post: Post, draft: Draft, video: VideoAsset) -> None:
    """Saves the draft's content into post, with new targets."""
    post.video = video
    post.title = draft.title
    post.caption = draft.caption
    post.copies = draft.copies
    post.cover_at_ms = draft.cover_at_ms
    post.tiktok = draft.tiktok if Platform.TIKTOK in draft.platforms else None
    post.save()
    post.targets.all().delete()
    accounts = _accounts_of(post.user)
    schedule = draft.schedule or Schedule()
    PostTarget.objects.bulk_create(
        PostTarget(
            post=post,
            platform=platform,
            account=accounts.get(platform),
            scheduled_at=schedule.time_for(platform),
        )
        for platform in draft.platforms
    )


def _video_of(user: User, draft: Draft) -> VideoAsset:
    """Locked, so that the cleanup cannot delete it before the post is saved."""
    if draft.video_id is None:
        raise refused("video_id", "missing")
    videos = VideoAsset.objects.select_for_update(no_key=True)
    video = videos.filter(user=user, pk=draft.video_id).first()
    if video is None:
        message = "No such video."
        raise NotFound(message)
    return video


def _accounts_of(user: User) -> dict[Platform, ConnectedAccount]:
    accounts = ConnectedAccount.objects.filter(user=user)
    return {Platform(account.platform): account for account in accounts}


def _check_platforms(user: User, draft: Draft, video: VideoAsset) -> None:
    issues = check_platforms(
        draft.platforms,
        caption=draft.caption,
        copies=draft.copies,
        size_bytes=video.size_bytes,
        duration=dt.timedelta(milliseconds=video.duration_ms),
        tiktok_privacy=draft.tiktok.privacy,
        health_by_platform={
            platform: health_of(account)
            for platform, account in _accounts_of(user).items()
        },
        plan=entitlements_for(user),
    )
    if issues:
        raise refused("platforms", *(issue.type for issue in issues))


def _check_schedule(schedule: Schedule, platforms: Iterable[Platform]) -> None:
    problem = check_schedule(schedule, platforms=platforms, now=timezone.now())
    if problem is not None:
        raise refused("schedule", problem.value)


def _lock_user(user: User) -> None:
    """One at a time per user, so that two requests with one key make one post.
    no_key: rows that point to the user can still be added meanwhile."""
    User.objects.select_for_update(no_key=True).get(pk=user.pk)


def _delete_draft(user: User, draft_id: uuid.UUID | None) -> None:
    Post.objects.filter(user=user, pk=draft_id, is_draft=True).delete()


def _locked_draft(user: User, draft_id: uuid.UUID) -> Post:
    post = found(_locked(user, draft_id))
    if not post.is_draft:
        raise refused("id", "notADraft")
    return post


def _locked_before_publishing(
    user: User, post_id: uuid.UUID
) -> tuple[Post, list[PostTarget]]:
    """Locks the targets too: publishing takes them one by one."""
    post = found(_locked(user, post_id))
    targets = list(post.targets.select_for_update())
    if not can_reschedule([t.status for t in targets], is_draft=post.is_draft):
        raise refused("id", "publishingStarted")
    return post, targets


def _locked(user: User, post_id: uuid.UUID) -> Post | None:
    return Post.objects.select_for_update().filter(user=user, pk=post_id).first()
