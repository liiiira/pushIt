from django.contrib import admin

from pushit.posts.models import Post, PostTarget


class PostTargetInline(admin.TabularInline):
    model = PostTarget
    extra = 0


@admin.register(Post)
class PostAdmin(admin.ModelAdmin):
    list_display = ("created_at", "user", "caption", "is_draft")
    list_filter = ("is_draft",)
    search_fields = ("user__email", "caption")
    inlines = (PostTargetInline,)
