from django.db import models


class EditOutcome(models.TextChoices):
    """lib/domain/enums/edit_outcome.dart."""

    APPLIED = "applied"
    NOT_SUPPORTED = "notSupported"
    FAILED = "failed"
