"""Browser pages that email links open: verify the address, reset the
password."""

from django.urls import path

from pushit.users.pages import reset_password, verify_email

urlpatterns = [
    path("verify-email/<uidb64>/<token>/", verify_email, name="verify-email"),
    path("reset-password/<uidb64>/<token>/", reset_password, name="reset-password"),
]
