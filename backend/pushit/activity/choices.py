"""Choices of the activity app. Values are the app's Dart enum names (API.md §1)."""

from django.db import models


class ActivityKind(models.TextChoices):
    """lib/domain/enums/activity_kind.dart."""

    PUBLISHED = "published"
    FAILED = "failed"
    RECONNECT_NEEDED = "reconnectNeeded"
    ASSISTED_REMINDER = "assistedReminder"
    ASSISTED_CONFIRMED = "assistedConfirmed"


class FeedbackKind(models.TextChoices):
    """lib/domain/enums/feedback_kind.dart."""

    PROBLEM = "problem"
    IDEA = "idea"
    OTHER = "other"
