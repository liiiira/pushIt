"""Activity's seam for other apps (docs/PLAN.md §Seams between apps)."""

import datetime as dt
import logging
import uuid

from django.db import transaction
from django.db.models import QuerySet
from django.utils import timezone

from pushit.activity.choices import ActivityKind, FeedbackKind
from pushit.activity.models import (
    ActivityItem,
    Device,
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


# The preference each push follows (docs/API.md §4.4).
_PREFERENCE_OF = {
    ActivityKind.PUBLISHED: "published",
    ActivityKind.FAILED: "failed",
    ActivityKind.RECONNECT_NEEDED: "reconnect_reminders",
    ActivityKind.ASSISTED_REMINDER: "assisted",
    ActivityKind.ASSISTED_CONFIRMED: "assisted",
}


def notify(
    user: User,
    kind: ActivityKind,
    *,
    post_id: uuid.UUID | None = None,
    post_title: str = "",
    platform: str = "",
    platform_count: int | None = None,
) -> None:
    """Pushes the activity item to each of the user's devices, if their
    preference for its kind allows it. Call it after the commit."""
    if not getattr(preferences_of(user), _PREFERENCE_OF[kind]):
        return
    tokens = list(user.devices.values_list("fcm_token", flat=True))
    if not tokens:
        return
    fields = {
        "kind": kind.value,
        "post_id": post_id,
        "post_title": post_title,
        "platform": platform,
        "platform_count": platform_count,
    }
    data = {key: str(value) for key, value in fields.items() if value not in (None, "")}
    # Imported here: tasks imports this module.
    from pushit.activity.tasks import send_push  # noqa: PLC0415

    send_push.delay(tokens, data)


def record_and_notify(
    user: User,
    kind: ActivityKind,
    *,
    post_id: uuid.UUID | None = None,
    post_title: str = "",
    platform: str = "",
    platform_count: int | None = None,
) -> ActivityItem:
    """The activity item now, and its push once the transaction commits, so a
    change rolled back is never announced."""
    fields = {
        "post_id": post_id,
        "post_title": post_title,
        "platform": platform,
        "platform_count": platform_count,
    }
    item = record(user, kind, **fields)
    transaction.on_commit(lambda: notify(user, kind, **fields))
    return item


def register_device(user: User, fcm_token: str) -> None:
    """The device's pushes go to [user] from now on, whoever had it before."""
    Device.objects.update_or_create(fcm_token=fcm_token, defaults={"user": user})


def forget_device(user: User, fcm_token: str) -> None:
    """[user] signed out on this device: it gets none of their pushes."""
    Device.objects.filter(user=user, fcm_token=fcm_token).delete()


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
    if kind not in FeedbackKind.values:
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
