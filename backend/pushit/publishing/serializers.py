"""Shapes of the publishing endpoints (docs/API.md §4.6) and of its health
check (docs/BACKEND.md §8)."""

from drf_spectacular.utils import inline_serializer
from rest_framework import serializers

from pushit.core.choices import Platform
from pushit.platforms.choices import DeleteMethod
from pushit.publishing.choices import DeletionOutcome, EditOutcome

PUBLISHING_HEALTH = inline_serializer(
    name="PublishingHealth", fields={"late": serializers.IntegerField()}
)


class SnoozeSerializer(serializers.Serializer):
    delay_ms = serializers.IntegerField(min_value=1)


class EditSerializer(serializers.Serializer):
    """The post's title (YouTube's too) and caption; at least one."""

    title = serializers.CharField(
        required=False,
        allow_null=True,
        allow_blank=True,
        max_length=100,
        trim_whitespace=False,
    )
    caption = serializers.CharField(
        required=False, allow_null=True, allow_blank=True, trim_whitespace=False
    )

    def validate(self, attrs: dict) -> dict:
        if attrs.get("title") is None and attrs.get("caption") is None:
            message = "Give a title, a caption or both."
            raise serializers.ValidationError(message, code="required")
        return attrs


class EditResultSerializer(serializers.Serializer):
    platform = serializers.ChoiceField(choices=Platform.choices)
    outcome = serializers.ChoiceField(choices=EditOutcome.choices)


class DeletionStepSerializer(serializers.Serializer):
    platform = serializers.ChoiceField(choices=Platform.choices)
    method = serializers.ChoiceField(choices=DeleteMethod.choices)
    outcome = serializers.ChoiceField(choices=DeletionOutcome.choices)
