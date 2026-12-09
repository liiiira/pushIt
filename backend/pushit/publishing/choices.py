"""How each platform answered an edit or a deletion (docs/API.md §4.6)."""

from django.db import models


class EditOutcome(models.TextChoices):
    """lib/domain/enums/edit_outcome.dart."""

    APPLIED = "applied"
    NOT_SUPPORTED = "notSupported"
    FAILED = "failed"


class DeletionOutcome(models.TextChoices):
    """lib/domain/enums/deletion_outcome.dart."""

    PENDING = "pending"
    REMOVED = "removed"
    AWAITING_USER = "awaitingUser"
    FAILED = "failed"
