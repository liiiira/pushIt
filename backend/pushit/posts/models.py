from typing import ClassVar

from django.conf import settings
from django.db import models

from pushit.accounts.models import ConnectedAccount
from pushit.core.choices import Platform
from pushit.core.models import BaseModel
from pushit.media.models import VideoAsset
from pushit.platforms.choices import TargetFailureReason
from pushit.posts.choices import TargetStatus
from pushit.posts.fields import CopiesField, TikTokSettingsField


class Post(BaseModel):
    """A draft, or a post to one or more platforms. Its status is derived
    (rules.derive_post_status), never stored.

    GET posts sends what changed since updated_at: a service that changes a
    target touches its post too.
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="posts"
    )
    # RESTRICT: a video goes only after its last post, or with the user.
    video = models.ForeignKey(
        VideoAsset, on_delete=models.RESTRICT, related_name="posts"
    )
    # The creator's name for the post, and YouTube's title; may be blank.
    title = models.CharField(max_length=100, blank=True, default="")
    caption = models.TextField(blank=True)
    # [{platform, title, text}], as in docs/API.md §4.6; titles are now the
    # post's own, so a copy's title stays null.
    copies = CopiesField(default=list, blank=True)
    cover_at_ms = models.PositiveIntegerField(default=0)
    # {privacy, allow_comments, ...}; null when TikTok is not a target.
    tiktok = TikTokSettingsField(null=True, blank=True)
    is_draft = models.BooleanField()
    # The Idempotency-Key that scheduled it, or first saved it as a draft.
    idempotency_key = models.CharField(max_length=255, blank=True, default="")

    class Meta:
        ordering = ("-created_at",)
        indexes: ClassVar[list] = [
            models.Index(fields=("user", "-created_at"), name="posts_user_recent"),
        ]

    def __str__(self) -> str:
        return self.caption[:40] or str(self.pk)

    def touch(self) -> None:
        """Saves only updated_at, so GET posts?updated_since sends the post
        again after a change to its targets."""
        self.save(update_fields=["updated_at"])


class PostTarget(BaseModel):
    """A post on one platform."""

    post = models.ForeignKey(Post, on_delete=models.CASCADE, related_name="targets")
    platform = models.CharField(max_length=16, choices=Platform.choices)
    account = models.ForeignKey(
        ConnectedAccount,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="post_targets",
    )
    scheduled_at = models.DateTimeField(null=True, blank=True)
    status = models.CharField(
        max_length=16, choices=TargetStatus.choices, default=TargetStatus.SCHEDULED
    )
    url = models.URLField(max_length=500, blank=True, default="")
    failure_reason = models.CharField(
        max_length=32, choices=TargetFailureReason.choices, blank=True, default=""
    )
    # Publishing (pushit/publishing): the platform's id for the post once it
    # answered; publish calls started (past the first, the platform is asked
    # whether it has the post already); when the current call started, to take
    # up one whose worker died; when the platform showed it published.
    remote_id = models.CharField(max_length=255, blank=True, default="")
    attempts = models.PositiveSmallIntegerField(default=0)
    attempt_started_at = models.DateTimeField(null=True, blank=True)
    published_at = models.DateTimeField(null=True, blank=True)
    views = models.PositiveBigIntegerField(default=0)
    likes = models.PositiveBigIntegerField(default=0)
    comments = models.PositiveBigIntegerField(default=0)
    # Null until the first statistics arrive.
    stats_refreshed_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints: ClassVar[list] = [
            models.UniqueConstraint(
                fields=("post", "platform"), name="posts_one_target_per_platform"
            ),
        ]
        indexes: ClassVar[list] = [
            # The tick's query: due targets, and those still on their way.
            models.Index(fields=("status", "scheduled_at"), name="posts_target_due"),
        ]

    def __str__(self) -> str:
        return f"{self.platform} {self.status}"
