"""docs/API.md §4.1: auth and the signed-in user."""

from django.urls import path
from rest_framework_simplejwt.views import TokenRefreshView

from pushit.users.views import (
    GoogleSignInView,
    MeView,
    PasswordResetView,
    RegisterView,
    ResendVerificationView,
    SignInView,
    SignOutView,
)

urlpatterns = [
    path("auth/register", RegisterView.as_view(), name="register"),
    path("auth/token", SignInView.as_view(), name="sign-in"),
    path("auth/token/refresh", TokenRefreshView.as_view(), name="token-refresh"),
    path("auth/google", GoogleSignInView.as_view(), name="google"),
    path("auth/sign-out", SignOutView.as_view(), name="sign-out"),
    path("auth/verification/resend", ResendVerificationView.as_view(), name="resend"),
    path("auth/password-reset", PasswordResetView.as_view(), name="password-reset"),
    path("me", MeView.as_view(), name="me"),
]
