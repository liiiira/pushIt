from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from pushit.media import storage
from pushit.media.frames import frame_key
from pushit.media.models import Upload, VideoAsset
from pushit.media.services import FRAME_LINK_SECONDS, PART_SIZE_BYTES, part_count


class StartUploadSerializer(serializers.Serializer):
    file_name = serializers.CharField(max_length=255)
    size_bytes = serializers.IntegerField()


class PartNumbersSerializer(serializers.Serializer):
    numbers = serializers.ListField(child=serializers.IntegerField())


class UploadSerializer(serializers.ModelSerializer):
    """docs/api/examples/uploads_create.json."""

    part_size_bytes = serializers.SerializerMethodField()
    part_count = serializers.SerializerMethodField()

    class Meta:
        model = Upload
        fields = ("id", "part_size_bytes", "part_count")

    def get_part_size_bytes(self, upload: Upload) -> int:
        return PART_SIZE_BYTES

    def get_part_count(self, upload: Upload) -> int:
        return part_count(upload)


class StoredPartSerializer(serializers.Serializer):
    number = serializers.IntegerField()
    size_bytes = serializers.IntegerField()


class UploadProgressSerializer(UploadSerializer):
    """docs/api/examples/uploads_get.json."""

    # The view asks storage and passes them in the context: serializing
    # never calls S3.
    stored_parts = serializers.SerializerMethodField()

    class Meta(UploadSerializer.Meta):
        fields = (*UploadSerializer.Meta.fields, "stored_parts")

    @extend_schema_field(StoredPartSerializer(many=True))
    def get_stored_parts(self, upload: Upload) -> list[dict]:
        return StoredPartSerializer(self.context["stored_parts"], many=True).data


class PartUrlSerializer(serializers.Serializer):
    number = serializers.IntegerField()
    url = serializers.URLField()
    expires_at = serializers.DateTimeField()


class PartUrlsSerializer(serializers.Serializer):
    """docs/api/examples/uploads_parts.json."""

    parts = PartUrlSerializer(many=True)


class VideoFrameSerializer(serializers.Serializer):
    at_ms = serializers.IntegerField()
    url = serializers.URLField()


class VideoAssetSerializer(serializers.ModelSerializer):
    """docs/api/examples/uploads_complete.json."""

    frames = serializers.SerializerMethodField()

    class Meta:
        model = VideoAsset
        fields = (
            *("id", "file_name", "duration_ms", "size_bytes", "width", "height"),
            "frames",
        )

    @extend_schema_field(VideoFrameSerializer(many=True))
    def get_frames(self, video: VideoAsset) -> list[dict]:
        """Signing a link needs no call to storage."""
        return [
            {
                "at_ms": at_ms,
                "url": storage.download_url(
                    frame_key(video.storage_key, at_ms), seconds=FRAME_LINK_SECONDS
                ),
            }
            for at_ms in video.frames_ms
        ]
