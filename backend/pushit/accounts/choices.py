"""Choices of the accounts app. Values are the app's Dart enum names (API.md §1)."""

from django.db import models


class AccountHealth(models.TextChoices):
    """lib/domain/enums/account_health.dart."""

    CONNECTED = "connected"
    EXPIRING_SOON = "expiringSoon"
    EXPIRED = "expired"
