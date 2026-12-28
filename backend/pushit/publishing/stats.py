"""Statistics (spec F12): the numbers of what a platform published, and
whether it still has it (spec F8)."""

import datetime as dt
import uuid

from django.db import transaction
from django.db.models import F, Q
from django.utils import timezone

from pushit.core.choices import Platform
from pushit.platforms.adapter import PlatformError
from pushit.platforms.capabilities import gives_numbers
from pushit.platforms.choices import RemoteStatus
from pushit.platforms.registry import adapter_for, is_available
from pushit.posts.choices import TargetStatus
from pushit.posts.models import PostTarget
from pushit.publishing import locks
from pushit.publishing.calls import check_sign_in, credentials_of

# Every few hours in the first week, then daily.
FIRST_WEEK = dt.timedelta(days=7)
EARLY_EVERY = dt.timedelta(hours=4)
LATER_EVERY = dt.timedelta(days=1)
# Targets one hourly run asks about; the rest wait an hour, oldest first.
BATCH = 500
# A post's first numbers come this long after it goes live, not at the next
# hourly run.
FIRST_AFTER = dt.timedelta(minutes=1)


def stats_due() -> list[uuid.UUID]:
    """Targets a platform published whose numbers are due, never-asked and
    oldest first. Left out, as they would never be refreshed and so come
    first every hour: those the creator confirmed (no numbers to fetch),
    those without an account or whose sign-in has ended, and those of a
    platform no adapter may speak for here, or that gives no numbers."""
    now = timezone.now()
    first_week = Q(published_at__gte=now - FIRST_WEEK)
    due = (
        Q(stats_refreshed_at__isnull=True)
        | (first_week & Q(stats_refreshed_at__lte=now - EARLY_EVERY))
        | (~first_week & Q(stats_refreshed_at__lte=now - LATER_EVERY))
    )
    return list(
        PostTarget.objects.filter(
            due,
            Q(account__sign_in_expires_at__isnull=True)
            | Q(account__sign_in_expires_at__gt=now),
            status=TargetStatus.PUBLISHED,
            account__isnull=False,
            platform__in=_asked(),
        )
        .exclude(remote_id="")
        .order_by(F("stats_refreshed_at").asc(nulls_first=True))
        .values_list("pk", flat=True)[:BATCH]
    )


def first_stats_due(target_id: uuid.UUID) -> bool:
    """A target the platform has published whose numbers were never asked."""
    return (
        PostTarget.objects.filter(
            pk=target_id,
            status=TargetStatus.PUBLISHED,
            stats_refreshed_at__isnull=True,
            platform__in=_asked(),
        )
        .exclude(remote_id="")
        .exists()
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
    try:
        adapter = adapter_for(Platform(target.platform))
        remote = adapter.status(credentials, target.remote_id)
        numbers = (
            None
            if remote.status == RemoteStatus.REMOVED
            else adapter.stats(credentials, target.remote_id)
        )
    except PlatformError as error:
        # Renews a refused sign-in for next time, or ends it: then this
        # account's posts are asked about no more.
        check_sign_in(target, credentials, error)
        return
    with transaction.atomic():
        post, target = locks.by_target_id(target_id)
        if post is None or target is None or target.status != TargetStatus.PUBLISHED:
            return
        if numbers is None:
            target.status = TargetStatus.REMOVED
            target.save(update_fields=["status"])
            post.touch()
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
            post.touch()


def _asked() -> list[Platform]:
    """The platforms whose numbers are asked here."""
    return [p for p in Platform if is_available(p) and gives_numbers(p)]
