"""Choices of the platform layer. Values are the app's Dart enum names (API.md §1)."""

from django.db import models


class DeleteMethod(models.TextChoices):
    """lib/domain/enums/delete_method.dart."""

    AUTOMATIC = "automatic"
    ASSISTED = "assisted"


class EditableField(models.TextChoices):
    """EditableField in lib/domain/rules/platform_capabilities.dart."""

    TITLE = "title"
    CAPTION = "caption"


class TargetFailureReason(models.TextChoices):
    """lib/domain/enums/target_failure_reason.dart."""

    SIGN_IN_EXPIRED = "signInExpired"
    REJECTED_BY_PLATFORM = "rejectedByPlatform"
    NETWORK = "network"
    UNKNOWN = "unknown"


class TikTokPrivacy(models.TextChoices):
    """lib/domain/enums/tiktok_privacy.dart."""

    EVERYONE = "everyone"
    FRIENDS = "friends"
    # A private account's followers.
    FOLLOWERS = "followers"
    ONLY_ME = "onlyMe"


class RemoteStatus(models.TextChoices):
    """What a platform says of a post. Server only: the app sees the target's
    status, which this one moves."""

    PROCESSING = "processing"
    PUBLISHED = "published"
    # Deleted, through pushIt or directly on the platform.
    REMOVED = "removed"
