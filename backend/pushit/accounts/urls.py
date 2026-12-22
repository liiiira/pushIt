"""docs/API.md §4.2: connected accounts; and §4.3's usage, which counts them."""

from django.urls import path

from pushit.accounts.views import (
    AccountsView,
    AccountView,
    ConnectView,
    OAuthCompleteView,
    ReconnectView,
    TikTokCreatorView,
    UsageView,
)

urlpatterns = [
    path("accounts", AccountsView.as_view(), name="accounts"),
    path("accounts/connect", ConnectView.as_view(), name="accounts-connect"),
    path(
        "accounts/oauth/complete",
        OAuthCompleteView.as_view(),
        name="accounts-oauth-complete",
    ),
    path(
        "accounts/<uuid:account_id>/reconnect",
        ReconnectView.as_view(),
        name="accounts-reconnect",
    ),
    path(
        "accounts/<uuid:account_id>/tiktok",
        TikTokCreatorView.as_view(),
        name="accounts-tiktok",
    ),
    path("accounts/<uuid:account_id>", AccountView.as_view(), name="account"),
    path("usage", UsageView.as_view(), name="usage"),
]
