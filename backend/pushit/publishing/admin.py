from django.contrib import admin

from pushit.publishing.models import DeletionJob, DeletionStep


class DeletionStepInline(admin.TabularInline):
    model = DeletionStep
    extra = 0


@admin.register(DeletionJob)
class DeletionJobAdmin(admin.ModelAdmin):
    list_display = ("created_at", "user", "post_id", "finished_at")
    search_fields = ("user__email", "post_id")
    inlines = (DeletionStepInline,)


@admin.register(DeletionStep)
class DeletionStepAdmin(admin.ModelAdmin):
    list_display = ("created_at", "job", "platform", "method", "outcome", "attempts")
    list_filter = ("platform", "outcome")
