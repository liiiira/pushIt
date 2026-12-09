"""docs/API.md §4.6: a target's retry, confirm and snooze, edit and delete
everywhere, and the publishing health check."""

from django.urls import path, register_converter

from pushit.core.converters import PlatformConverter
from pushit.publishing.views import (
    PostDeletionView,
    PostEditView,
    PublishingHealthView,
    TargetConfirmView,
    TargetRetryView,
    TargetSnoozeView,
)

register_converter(PlatformConverter, "platform")

_TARGET = "posts/<uuid:post_id>/targets/<platform:platform>"

urlpatterns = [
    path("health/publishing", PublishingHealthView.as_view(), name="health-publishing"),
    path(
        "posts/<uuid:post_id>/deletion",
        PostDeletionView.as_view(),
        name="post-deletion",
    ),
    path("posts/<uuid:post_id>/edit", PostEditView.as_view(), name="post-edit"),
    path(f"{_TARGET}/retry", TargetRetryView.as_view(), name="target-retry"),
    path(f"{_TARGET}/confirm", TargetConfirmView.as_view(), name="target-confirm"),
    path(f"{_TARGET}/snooze", TargetSnoozeView.as_view(), name="target-snooze"),
]
