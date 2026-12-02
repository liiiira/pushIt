from django.contrib import admin

from pushit.billing.models import MonthlyUsage, Subscription


@admin.register(Subscription)
class SubscriptionAdmin(admin.ModelAdmin):
    list_display = ("user", "tier", "period", "renews_on")
    list_filter = ("tier", "period")
    search_fields = ("user__email",)


@admin.register(MonthlyUsage)
class MonthlyUsageAdmin(admin.ModelAdmin):
    list_display = ("user", "month", "posts")
    search_fields = ("user__email",)
