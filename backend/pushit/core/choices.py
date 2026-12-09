"""Choices shared across apps. Values are the app's Dart enum names (API.md §1)."""

from collections.abc import Callable, Iterable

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


def in_platform_order[T](
    items: Iterable[T], key: Callable[[T], str] | None = None
) -> list[T]:
    """Sorted as Platform lists them, the app's order; key gives each item's
    platform (the item itself by default)."""
    platform_of = key or str
    return sorted(items, key=lambda item: _PLATFORM_INDEX[platform_of(item)])


_PLATFORM_INDEX = {platform: index for index, platform in enumerate(Platform.values)}


class AccountMode(models.TextChoices):
    """lib/domain/enums/account_mode.dart."""

    AUTOMATIC = "automatic"
    ASSISTED = "assisted"
