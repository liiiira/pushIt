from rest_framework import serializers

from pushit.activity.choices import ActivityKind
from pushit.activity.models import ActivityItem
from pushit.core.choices import Platform
from pushit.core.serializers import NullWhenBlank


class ActivityItemSerializer(NullWhenBlank, serializers.ModelSerializer):
    """docs/api/examples/activity_list.json, one item. What an item does not
    have is null, as the app's fields are."""

    null_when_blank = ("post_title", "platform")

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
