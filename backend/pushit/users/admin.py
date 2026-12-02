from django.contrib import admin

from pushit.users.models import User


@admin.register(User)
class UserAdmin(admin.ModelAdmin):
    list_display = ("email", "name", "is_email_verified", "is_staff", "created_at")
    search_fields = ("email", "name")
    readonly_fields = ("id", "password", "last_login", "created_at", "updated_at")
