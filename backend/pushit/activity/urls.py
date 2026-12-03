from django.urls import path

from pushit.activity.views import (
    ActivityView,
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
]
