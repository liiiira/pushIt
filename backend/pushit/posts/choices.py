"""Choices of posts. Values are the app's Dart enum names (API.md §1)."""

from django.db import models


class TargetStatus(models.TextChoices):
    """lib/domain/enums/target_status.dart."""

    SCHEDULED = "scheduled"
    UPLOADING = "uploading"
    PROCESSING = "processing"
    PUBLISHED = "published"
    FAILED = "failed"
    AWAITING_USER = "awaitingUser"
    REMOVED = "removed"


class PostStatus(models.TextChoices):
    """lib/domain/enums/post_status.dart. Derived, never stored."""

    DRAFT = "draft"
    SCHEDULED = "scheduled"
    PUBLISHING = "publishing"
    PUBLISHED = "published"
    PARTIALLY_FAILED = "partiallyFailed"
    FAILED = "failed"


class ScheduleProblem(models.TextChoices):
    """ScheduleProblem in lib/domain/rules/schedule_rules.dart."""

    NO_PLATFORMS = "noPlatforms"
    MISSING_TIME = "missingTime"
    IN_THE_PAST = "inThePast"
