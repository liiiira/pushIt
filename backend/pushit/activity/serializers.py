from typing import Any

from rest_framework import serializers

from pushit.activity.models import ActivityItem, ActivityKind
from pushit.core.choices import Platform


class ActivityItemSerializer(serializers.ModelSerializer):
    """docs/api/examples/activity_list.json, one item. What an item does not
    have is null, as the app's fields are."""

    kind = serializers.ChoiceField(choices=ActivityKind.choices)
    post_title = serializers.CharField(allow_null=True)
    platform = serializers.ChoiceField(choices=Platform.choices, allow_null=True)

    class Meta:
        model = ActivityItem
        fields = (
            "id",
            "kind",
            "occurred_at",
            "post_id",
            "post_title",
            "platform",
            "platform_count",
        )

    def to_representation(self, instance: ActivityItem) -> dict[str, Any]:
        data = super().to_representation(instance)
        for key in ("post_title", "platform"):
            data[key] = data[key] or None
        return data


class NotificationPreferencesSerializer(serializers.Serializer):
    """docs/api/examples/settings_notifications.json; PUT needs all five."""

    published = serializers.BooleanField()
    failed = serializers.BooleanField()
    reconnect_reminders = serializers.BooleanField()
    assisted = serializers.BooleanField()
    weekly_plan = serializers.BooleanField()


class FeedbackSerializer(serializers.Serializer):
    """Shapes only: the rules and their codes are in services.send_feedback."""

    kind = serializers.CharField(allow_blank=True)
    message = serializers.CharField(allow_blank=True, trim_whitespace=False)
    device_details = serializers.CharField(
        allow_null=True, allow_blank=True, required=False, default=None
    )


class DeviceSerializer(serializers.Serializer):
    fcm_token = serializers.CharField(max_length=512)
