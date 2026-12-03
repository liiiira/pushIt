from typing import ClassVar

from django.conf import settings
from django.db import models
from django.utils import timezone

from pushit.core.choices import Platform
from pushit.core.models import BaseModel


class ActivityKind(models.TextChoices):
    """lib/domain/enums/activity_kind.dart."""

    PUBLISHED = "published"
    FAILED = "failed"
    RECONNECT_NEEDED = "reconnectNeeded"
    ASSISTED_REMINDER = "assistedReminder"
    ASSISTED_CONFIRMED = "assistedConfirmed"


class ActivityItem(BaseModel):
    """One line of the activity screen (B3), kept 30 days.

    post_id and post_title are copied, not a foreign key: activity sits below
    posts in the app order (docs/BACKEND.md §4), and the line outlives the post.
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="activity"
    )
    kind = models.CharField(max_length=32, choices=ActivityKind.choices)
    occurred_at = models.DateTimeField(default=timezone.now)
    post_id = models.UUIDField(null=True, blank=True)
    post_title = models.CharField(max_length=255, blank=True, default="")
    platform = models.CharField(
        max_length=16, choices=Platform.choices, blank=True, default=""
    )
    platform_count = models.PositiveSmallIntegerField(null=True, blank=True)

    class Meta:
        ordering = ("-occurred_at",)
        indexes: ClassVar[list] = [
            models.Index(fields=("user", "-occurred_at"), name="activity_user_recent"),
        ]

    def __str__(self) -> str:
        return f"{self.kind} {self.occurred_at:%Y-%m-%d %H:%M}"


class NotificationPreferences(BaseModel):
    """Which pushes the creator wants (docs/API.md §4.4). No row: the defaults."""

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="notification_preferences",
    )
    published = models.BooleanField(default=True)
    failed = models.BooleanField(default=True)
    reconnect_reminders = models.BooleanField(default=True)
    assisted = models.BooleanField(default=True)
    weekly_plan = models.BooleanField(default=False)

    def __str__(self) -> str:
        return f"{self.user_id}"


class Feedback(BaseModel):
    """A message to the team from H6, read in the admin."""

    class Kind(models.TextChoices):
        """lib/domain/enums/feedback_kind.dart."""

        PROBLEM = "problem"
        IDEA = "idea"
        OTHER = "other"

    MESSAGE_MAX = 5000
    DEVICE_DETAILS_MAX = 500

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="feedback"
    )
    kind = models.CharField(max_length=16, choices=Kind.choices)
    message = models.TextField(max_length=MESSAGE_MAX)
    # Empty when the creator turned the device details switch off.
    device_details = models.CharField(
        max_length=DEVICE_DETAILS_MAX, blank=True, default=""
    )

    class Meta:
        ordering = ("-created_at",)
        verbose_name_plural = "feedback"

    def __str__(self) -> str:
        return f"{self.kind}: {self.message[:40]}"


class Device(BaseModel):
    """A phone that gets the creator's pushes (docs/API.md §4.4, Push).

    The token belongs to the device: whoever registers it last gets its
    pushes.
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="devices"
    )
    fcm_token = models.CharField(max_length=512, unique=True)

    def __str__(self) -> str:
        return f"{self.user_id}:…{self.fcm_token[-6:]}"
