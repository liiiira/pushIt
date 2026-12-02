from django.urls import path
from rest_framework_simplejwt.views import TokenRefreshView

from pushit.users.views import MeView, RegisterView, SignInView, SignOutView

urlpatterns = [
    path("auth/register", RegisterView.as_view(), name="register"),
    path("auth/token", SignInView.as_view(), name="sign-in"),
    path("auth/token/refresh", TokenRefreshView.as_view(), name="token-refresh"),
    path("auth/sign-out", SignOutView.as_view(), name="sign-out"),
    path("me", MeView.as_view(), name="me"),
]
