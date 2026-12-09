"""docs/API.md §4.4: activity, notification settings, feedback, devices."""

from django.urls import path

from pushit.activity.views import (
    ActivityView,
    DevicesView,
    FeedbackView,
    NotificationPreferencesView,
)

urlpatterns = [
    path("activity", ActivityView.as_view(), name="activity"),
    path(
        "settings/notifications",
        NotificationPreferencesView.as_view(),
        name="settings-notifications",
    ),
    path("feedback", FeedbackView.as_view(), name="feedback"),
    path("devices", DevicesView.as_view(), name="devices"),
]
