from django.contrib import admin

from pushit.media.models import Upload, VideoAsset


@admin.register(VideoAsset)
class VideoAssetAdmin(admin.ModelAdmin):
    list_display = ("created_at", "user", "file_name", "duration_ms", "size_bytes")
    search_fields = ("user__email", "file_name")


@admin.register(Upload)
class UploadAdmin(admin.ModelAdmin):
    list_display = ("created_at", "user", "file_name", "size_bytes", "video")
    search_fields = ("user__email", "file_name")
