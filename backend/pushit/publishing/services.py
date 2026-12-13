"""The creator's actions on a target (docs/API.md §4.6): retry, confirm,
snooze. Locks are taken as publishing.locks says."""

import datetime as dt
import uuid

from django.db import transaction
from django.utils import timezone

from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import health_of
from pushit.activity.choices import ActivityKind
from pushit.core.choices import Platform
from pushit.core.errors import NotFound, refused
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.publishing import deletion, locks
from pushit.publishing.notices import tell
from pushit.users.models import User


def retry(user: User, post_id: uuid.UUID, platform: Platform) -> None:
    """A failed target goes back to scheduled, now. Its earlier calls count as
    one attempt, so the first call asks the platform before publishing: a post
    it already has is not published again."""
    now = timezone.now()
    with transaction.atomic():
        post, target = _owned_target(user, post_id, platform)
        if target.status != TargetStatus.FAILED:
            raise refused("status", "notFailed")
        # A disconnected account left the target without one: the platform's
        # account connected since then takes it. (Reconnecting keeps the same
        # account, so a target still pointing to one keeps it.)
        account = (
            target.account
            or ConnectedAccount.objects.filter(
                user=user, platform=target.platform
            ).first()
        )
        if account is None or health_of(account, now) == AccountHealth.EXPIRED:
            raise refused("account", "expired")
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
        post.touch()


def confirm(user: User, post_id: uuid.UUID, platform: Platform) -> None:
    """The creator posted it themselves (assisted): published, with no link,
    and an assistedConfirmed item."""
    with transaction.atomic():
        post, target = _owned_target(user, post_id, platform)
        if deletion.confirm_step(post, target):
            return
        _require_waiting(target)
        target.status = TargetStatus.PUBLISHED
        target.published_at = timezone.now()
        target.save(update_fields=["status", "published_at"])
        post.touch()
        tell(post, ActivityKind.ASSISTED_CONFIRMED, platform=target.platform)


def snooze(
    user: User, post_id: uuid.UUID, platform: Platform, delay: dt.timedelta
) -> None:
    """Asks again later: the target is scheduled `delay` from now."""
    with transaction.atomic():
        post, target = _owned_target(user, post_id, platform)
        _require_waiting(target)
        target.status = TargetStatus.SCHEDULED
        target.scheduled_at = timezone.now() + delay
        target.save(update_fields=["status", "scheduled_at"])
        post.touch()


def _owned_target(
    user: User, post_id: uuid.UUID, platform: Platform
) -> tuple[Post, PostTarget]:
    """Locked. A draft, or a platform the post is not on, is not found."""
    post, target = locks.post_and_target(
        Post.objects.filter(user=user, pk=post_id, is_draft=False), platform=platform
    )
    if post is None or target is None:
        message = "No such post on this platform."
        raise NotFound(message)
    return post, target


def _require_waiting(target: PostTarget) -> None:
    """Confirm and snooze: the creator's turn, or not yet started."""
    if target.status not in (TargetStatus.AWAITING_USER, TargetStatus.SCHEDULED):
        raise refused("status", "notWaiting")
