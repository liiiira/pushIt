"""docs/API.md §4.3: plans, subscription, purchases, referral. Usage counts
the connected accounts, so accounts serves it."""

from django.urls import path

from pushit.billing.views import (
    PlansView,
    PurchasesView,
    ReferralView,
    SubscriptionView,
)

urlpatterns = [
    path("plans", PlansView.as_view(), name="plans"),
    path("subscription", SubscriptionView.as_view(), name="subscription"),
    path("billing/purchases", PurchasesView.as_view(), name="billing-purchases"),
    path("referral", ReferralView.as_view(), name="referral"),
]
