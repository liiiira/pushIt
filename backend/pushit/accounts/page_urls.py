"""Browser pages of a connection: the sandbox's consent page, the sign-in
page of a platform without a consent page for pushIt (Bluesky), and the
platforms' callback."""

from django.urls import path

from pushit.accounts.pages import oauth_callback, password_sign_in, sandbox_consent

urlpatterns = [
    path("oauth/sandbox/consent", sandbox_consent, name="sandbox-consent"),
    path("oauth/<str:platform>/sign-in", password_sign_in, name="password-sign-in"),
    path("oauth/<str:platform>/callback", oauth_callback, name="oauth-callback"),
]
