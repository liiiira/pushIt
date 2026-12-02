"""Activity's seam for other apps (docs/PLAN.md §Cross-agent seams)."""

import logging
import uuid

from pushit.activity.models import ActivityItem, ActivityKind
from pushit.users.models import User

logger = logging.getLogger(__name__)


def record(
    user: User,
    kind: ActivityKind,
    *,
    post_id: uuid.UUID | None = None,
    post_title: str = "",
    platform: str = "",
    platform_count: int | None = None,
) -> ActivityItem:
    """Adds a line to the user's activity screen."""
    return ActivityItem.objects.create(
        user=user,
        kind=kind,
        post_id=post_id,
        post_title=post_title,
        platform=platform,
        platform_count=platform_count,
    )


def notify(
    user: User,
    kind: ActivityKind,
    *,
    post_id: uuid.UUID | None = None,
    platform: str = "",
) -> None:
    """Sends the user a push for this event, if their preferences allow it.

    Logs only until push notifications exist (slice A6); callers need not change.
    """
    logger.info(
        "push %s to user %s (post %s, platform %s)",
        kind.value,
        user.id,
        post_id,
        platform or "-",
    )
