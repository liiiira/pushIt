from django.urls import path

from pushit.accounts.views import AccountsView, AccountView, ConnectView, ReconnectView

urlpatterns = [
    path("accounts", AccountsView.as_view(), name="accounts"),
    path("accounts/connect", ConnectView.as_view(), name="accounts-connect"),
    path(
        "accounts/<uuid:account_id>/reconnect",
        ReconnectView.as_view(),
        name="accounts-reconnect",
    ),
    path("accounts/<uuid:account_id>", AccountView.as_view(), name="account"),
]
