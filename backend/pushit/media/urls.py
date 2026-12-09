"""docs/API.md §4.5: uploads."""

from django.urls import path

from pushit.media.views import (
    UploadCompleteView,
    UploadPartsView,
    UploadsView,
    UploadView,
)

urlpatterns = [
    path("uploads", UploadsView.as_view(), name="uploads"),
    path("uploads/<uuid:upload_id>", UploadView.as_view(), name="upload"),
    path(
        "uploads/<uuid:upload_id>/parts", UploadPartsView.as_view(), name="upload-parts"
    ),
    path(
        "uploads/<uuid:upload_id>/complete",
        UploadCompleteView.as_view(),
        name="upload-complete",
    ),
]
