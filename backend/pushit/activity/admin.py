from django.contrib import admin

from pushit.activity.models import ActivityItem


@admin.register(ActivityItem)
class ActivityItemAdmin(admin.ModelAdmin):
    list_display = ("occurred_at", "user", "kind", "platform", "post_title")
    list_filter = ("kind", "platform")
    search_fields = ("user__email", "post_title")
