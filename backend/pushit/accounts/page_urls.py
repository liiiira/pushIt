"""Browser pages of a connection: the sandbox's consent page and the
platforms' callback."""

from django.urls import path

from pushit.accounts.pages import oauth_callback, sandbox_consent

urlpatterns = [
    path("oauth/sandbox/consent", sandbox_consent, name="sandbox-consent"),
    path("oauth/<str:platform>/callback", oauth_callback, name="oauth-callback"),
]
