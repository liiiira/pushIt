from django.contrib import admin

from pushit.accounts.models import ConnectedAccount


@admin.register(ConnectedAccount)
class ConnectedAccountAdmin(admin.ModelAdmin):
    list_display = ("platform", "handle", "user", "mode", "sign_in_expires_at")
    list_filter = ("platform", "mode")
    search_fields = ("handle", "user__email")
    exclude = ("access_token", "refresh_token")
