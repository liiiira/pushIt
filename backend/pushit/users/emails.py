"""The two emails pushIt sends (spec F1). Links open server pages, not the app."""

from django.conf import settings
from django.contrib.auth.tokens import default_token_generator
from django.core.mail import send_mail
from django.urls import reverse
from django.utils.encoding import force_bytes
from django.utils.http import urlsafe_base64_encode

from pushit.users.models import User
from pushit.users.tokens import email_verification_token


def send_verification(user: User) -> None:
    link = _link("verify-email", user, email_verification_token.make_token(user))
    send_mail(
        subject="Verify your email for pushIt",
        message=(
            f"Open this link to verify your email:\n{link}\n\n"
            "If you did not create a pushIt account, ignore this email."
        ),
        from_email=None,
        recipient_list=[user.email],
    )


def send_password_reset(user: User) -> None:
    link = _link("reset-password", user, default_token_generator.make_token(user))
    send_mail(
        subject="Reset your pushIt password",
        message=(
            f"Open this link to choose a new password:\n{link}\n\n"
            "If you did not ask for this, ignore this email."
        ),
        from_email=None,
        recipient_list=[user.email],
    )


def _link(route: str, user: User, token: str) -> str:
    uid = urlsafe_base64_encode(force_bytes(user.pk))
    path = reverse(route, kwargs={"uidb64": uid, "token": token})
    return settings.PUBLIC_BASE_URL.rstrip("/") + path
