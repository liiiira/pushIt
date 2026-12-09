"""docs/API.md §4.3: plans, subscription, usage, purchases, referral."""

from django.urls import path

from pushit.billing.views import (
    PlansView,
    PurchasesView,
    ReferralView,
    SubscriptionView,
    UsageView,
)

urlpatterns = [
    path("plans", PlansView.as_view(), name="plans"),
    path("subscription", SubscriptionView.as_view(), name="subscription"),
    path("usage", UsageView.as_view(), name="usage"),
    path("billing/purchases", PurchasesView.as_view(), name="billing-purchases"),
    path("referral", ReferralView.as_view(), name="referral"),
]
