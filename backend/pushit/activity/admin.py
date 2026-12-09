from django.contrib import admin
from django.http import HttpRequest

from pushit.activity.models import (
    ActivityItem,
    Device,
    Feedback,
    NotificationPreferences,
)


@admin.register(ActivityItem)
class ActivityItemAdmin(admin.ModelAdmin):
    list_display = ("occurred_at", "user", "kind", "platform", "post_title")
    list_filter = ("kind", "platform")
    search_fields = ("user__email", "post_title")


@admin.register(Feedback)
class FeedbackAdmin(admin.ModelAdmin):
    """The team reads feedback; nobody writes it here."""

    list_display = ("created_at", "user", "kind", "message")
    list_filter = ("kind",)
    search_fields = ("user__email", "message")
    readonly_fields = ("user", "kind", "message", "device_details", "created_at")

    def has_add_permission(self, request: HttpRequest) -> bool:
        return False

    def has_change_permission(
        self, request: HttpRequest, obj: Feedback | None = None
    ) -> bool:
        return False


@admin.register(Device)
class DeviceAdmin(admin.ModelAdmin):
    list_display = ("user", "created_at", "updated_at")
    search_fields = ("user__email",)
    # The token reaches the creator's phone; it is not shown.
    exclude = ("fcm_token",)


@admin.register(NotificationPreferences)
class NotificationPreferencesAdmin(admin.ModelAdmin):
    list_display = ("user", "published", "failed", "reconnect_reminders", "assisted")
    search_fields = ("user__email",)
