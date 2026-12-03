"""Choices shared across apps. Values are the app's Dart enum names (API.md §1)."""

from django.db import models


class Platform(models.TextChoices):
    """lib/domain/enums/platform_id.dart, in the same order."""

    YOUTUBE = "youtube", "YouTube"
    INSTAGRAM = "instagram", "Instagram"
    TIKTOK = "tiktok", "TikTok"
    FACEBOOK = "facebook", "Facebook"
    THREADS = "threads", "Threads"
    LINKEDIN = "linkedin", "LinkedIn"
    BLUESKY = "bluesky", "Bluesky"
    X = "x", "X"


class AccountMode(models.TextChoices):
    """lib/domain/enums/account_mode.dart."""

    AUTOMATIC = "automatic"
    ASSISTED = "assisted"
