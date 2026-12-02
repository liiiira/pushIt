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
