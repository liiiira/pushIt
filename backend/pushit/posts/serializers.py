"""Shapes of docs/API.md §4.6. The rules are in services and rules."""

import datetime as dt
from typing import Any

from rest_framework import serializers

from pushit.core.choices import Platform
from pushit.media.serializers import VideoAssetSerializer
from pushit.platforms.choices import TargetFailureReason, TikTokPrivacy
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.posts.rules import Schedule
from pushit.posts.services import Draft

_PLATFORM_ORDER = {platform: index for index, platform in enumerate(Platform.values)}


class CopySerializer(serializers.Serializer):
    platform = serializers.ChoiceField(choices=Platform.choices)
    title = serializers.CharField(
        allow_null=True, allow_blank=True, trim_whitespace=False
    )
    text = serializers.CharField(allow_blank=True, trim_whitespace=False)


class TikTokSerializer(serializers.Serializer):
    privacy = serializers.ChoiceField(choices=TikTokPrivacy.choices, allow_null=True)
    allow_comments = serializers.BooleanField()
    allow_duet = serializers.BooleanField()
    allow_stitch = serializers.BooleanField()
    is_commercial = serializers.BooleanField()


class ScheduleSerializer(serializers.Serializer):
    """Exactly one of the two."""

    same_time = serializers.DateTimeField(required=False)
    per_platform = serializers.DictField(
        child=serializers.DateTimeField(), required=False
    )

    def validate_per_platform(
        self, times: dict[str, dt.datetime]
    ) -> dict[Platform, dt.datetime]:
        unknown = times.keys() - set(Platform.values)
        if unknown:
            message = f"Unknown platforms: {', '.join(sorted(unknown))}."
            raise serializers.ValidationError(message)
        return {Platform(name): time for name, time in times.items()}

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        if len(attrs) != 1:
            message = "Give either same_time or per_platform."
            raise serializers.ValidationError(message)
        return attrs

    def to_schedule(self) -> Schedule:
        return Schedule(**self.validated_data)


class DraftSerializer(serializers.Serializer):
    video_id = serializers.UUIDField(allow_null=True)
    caption = serializers.CharField(allow_blank=True, trim_whitespace=False)
    platforms = serializers.ListField(
        child=serializers.ChoiceField(choices=Platform.choices)
    )
    copies = CopySerializer(many=True)
    cover_at_ms = serializers.IntegerField(min_value=0)
    tiktok = TikTokSerializer()
    schedule = ScheduleSerializer(allow_null=True)


def draft_from(data: dict[str, Any]) -> Draft:
    """From the validated data of a DraftSerializer."""
    schedule = data["schedule"]
    return Draft(
        video_id=data["video_id"],
        caption=data["caption"],
        platforms=frozenset(Platform(name) for name in data["platforms"]),
        copies=[dict(copy) for copy in data["copies"]],
        cover_at_ms=data["cover_at_ms"],
        tiktok=dict(data["tiktok"]),
        schedule=None if schedule is None else Schedule(**schedule),
    )


class SchedulePostSerializer(serializers.Serializer):
    draft = DraftSerializer()
    draft_id = serializers.UUIDField(allow_null=True, required=False, default=None)


class PostStatsSerializer(serializers.ModelSerializer):
    refreshed_at = serializers.DateTimeField(source="stats_refreshed_at")

    class Meta:
        model = PostTarget
        fields = ("views", "likes", "comments", "refreshed_at")


class PostTargetSerializer(serializers.ModelSerializer):
    """What a target does not have is null, as the app's fields are."""

    platform = serializers.ChoiceField(choices=Platform.choices)
    account_id = serializers.UUIDField(allow_null=True)
    status = serializers.ChoiceField(choices=TargetStatus.choices)
    url = serializers.URLField(allow_null=True)
    stats = PostStatsSerializer(source="*", allow_null=True)
    failure_reason = serializers.ChoiceField(
        choices=TargetFailureReason.choices, allow_null=True
    )

    class Meta:
        model = PostTarget
        fields = (
            "platform",
            "account_id",
            "scheduled_at",
            "status",
            "url",
            "stats",
            "failure_reason",
        )

    def to_representation(self, instance: PostTarget) -> dict[str, Any]:
        data = super().to_representation(instance)
        for key in ("url", "failure_reason"):
            data[key] = data[key] or None
        if instance.stats_refreshed_at is None:
            data["stats"] = None
        return data


class PostSerializer(serializers.ModelSerializer):
    """docs/api/examples/posts_get.json. Targets in Platform order."""

    video = VideoAssetSerializer()
    copies = CopySerializer(many=True)
    tiktok = TikTokSerializer(allow_null=True)
    targets = PostTargetSerializer(many=True)

    class Meta:
        model = Post
        fields = (
            "id",
            "video",
            "caption",
            "copies",
            "cover_at_ms",
            "tiktok",
            "targets",
            "is_draft",
            "created_at",
            "updated_at",
        )

    def to_representation(self, instance: Post) -> dict[str, Any]:
        data = super().to_representation(instance)
        data["targets"].sort(key=lambda target: _PLATFORM_ORDER[target["platform"]])
        return data


class PostsQuerySerializer(serializers.Serializer):
    updated_since = serializers.DateTimeField(required=False, default=None)


class PostListSerializer(serializers.Serializer):
    """docs/api/examples/posts_list.json."""

    ids = serializers.ListField(child=serializers.UUIDField())
    posts = PostSerializer(many=True)
    as_of = serializers.DateTimeField()
