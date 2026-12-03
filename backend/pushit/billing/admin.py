from django.contrib import admin

from pushit.billing.models import MonthlyUsage, Purchase, Subscription


@admin.register(Subscription)
class SubscriptionAdmin(admin.ModelAdmin):
    list_display = ("user", "tier", "period", "renews_on")
    list_filter = ("tier", "period")
    search_fields = ("user__email",)


@admin.register(MonthlyUsage)
class MonthlyUsageAdmin(admin.ModelAdmin):
    list_display = ("user", "month", "posts")
    search_fields = ("user__email",)


@admin.register(Purchase)
class PurchaseAdmin(admin.ModelAdmin):
    list_display = ("user", "product_id", "expires_at", "created_at")
    search_fields = ("user__email",)
    # The token grants the plan; it is not shown.
    exclude = ("purchase_token",)
