"""Activity's seam for other apps (docs/PLAN.md §Cross-agent seams)."""

import datetime as dt
import logging
import uuid

from django.db.models import QuerySet
from django.utils import timezone

from pushit.activity.models import (
    ActivityItem,
    ActivityKind,
    Feedback,
    NotificationPreferences,
)
from pushit.core.errors import ValidationFailed
from pushit.users.models import User

# How long the activity screen remembers (docs/API.md §4.4).
KEPT_FOR = dt.timedelta(days=30)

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


def recent_activity(user: User) -> QuerySet[ActivityItem]:
    """The last 30 days, newest first, even before the daily cleanup ran."""
    return ActivityItem.objects.filter(
        user=user, occurred_at__gte=timezone.now() - KEPT_FOR
    ).order_by("-occurred_at")


def forget_old_activity() -> int:
    """Deletes the items older than 30 days; returns how many."""
    deleted, _ = ActivityItem.objects.filter(
        occurred_at__lt=timezone.now() - KEPT_FOR
    ).delete()
    return deleted


def preferences_of(user: User) -> NotificationPreferences:
    """The saved preferences, or the defaults (not saved)."""
    saved = NotificationPreferences.objects.filter(user=user).first()
    return saved or NotificationPreferences(user=user)


def save_preferences(user: User, **choices: bool) -> NotificationPreferences:
    preferences, _ = NotificationPreferences.objects.update_or_create(
        user=user, defaults=choices
    )
    return preferences


def send_feedback(
    user: User, *, kind: str, message: str, device_details: str | None
) -> Feedback:
    """Stores a message for the team. The message is trimmed and required."""
    message = message.strip()
    details = (device_details or "").strip()
    fields: dict[str, list[str]] = {}
    if kind not in Feedback.Kind.values:
        fields["kind"] = ["unknown"]
    if not message:
        fields["message"] = ["required"]
    elif len(message) > Feedback.MESSAGE_MAX:
        fields["message"] = ["too_long"]
    if len(details) > Feedback.DEVICE_DETAILS_MAX:
        fields["device_details"] = ["too_long"]
    if fields:
        error = "The feedback could not be sent."
        raise ValidationFailed(error, fields=fields)
    return Feedback.objects.create(
        user=user, kind=kind, message=message, device_details=details
    )
