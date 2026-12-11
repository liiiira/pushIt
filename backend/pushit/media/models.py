from django.conf import settings
from django.db import models

from pushit.core.models import BaseModel


class VideoAsset(BaseModel):
    """A video in storage, ready to be posted."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="videos"
    )
    file_name = models.CharField(max_length=255)
    duration_ms = models.PositiveIntegerField()
    size_bytes = models.PositiveBigIntegerField()
    # As shown, so a portrait video is taller than wide.
    width = models.PositiveIntegerField()
    height = models.PositiveIntegerField()
    storage_key = models.CharField(max_length=255, unique=True)
    # The times, in ms, of the frames stored for it (media.frames): the cover
    # choices of D6. Fewer, or none, when cutting them failed.
    frames_ms = models.JSONField(default=list, blank=True)

    def __str__(self) -> str:
        return self.file_name


class Upload(BaseModel):
    """One S3 multipart upload. The phone sends the parts straight to storage."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="uploads"
    )
    file_name = models.CharField(max_length=255)
    size_bytes = models.PositiveBigIntegerField()
    storage_key = models.CharField(max_length=255, unique=True)
    # Storage's id for the upload (S3 UploadId).
    multipart_id = models.TextField()
    # Set once complete; the video then owns the stored file.
    video = models.OneToOneField(
        VideoAsset, on_delete=models.CASCADE, null=True, blank=True
    )

    def __str__(self) -> str:
        return self.file_name
