"""The two emails pushIt sends (spec F1). Links open server pages, not the app."""

import logging
import smtplib

from django.conf import settings
from django.contrib.auth.tokens import default_token_generator
from django.core.mail import send_mail
from django.template.loader import render_to_string
from django.urls import reverse
from django.utils.encoding import force_bytes
from django.utils.http import urlsafe_base64_encode

from pushit.users.models import User
from pushit.users.tokens import email_verification_token

logger = logging.getLogger(__name__)


def send_verification(user: User) -> None:
    link = _link("verify-email", user, email_verification_token.make_token(user))
    _send(user, "Verify your email for pushIt", "users/emails/verification.txt", link)


def send_password_reset(user: User) -> None:
    link = _link("reset-password", user, default_token_generator.make_token(user))
    _send(user, "Reset your pushIt password", "users/emails/password_reset.txt", link)


def _send(user: User, subject: str, template: str, link: str) -> None:
    """Plain text: the templates turn autoescape off.

    A provider that fails is logged, not raised: the request goes on (an
    account made is kept), and the creator can ask for the email again.
    """
    message = render_to_string(template, {"link": link}).strip()
    try:
        send_mail(subject, message, from_email=None, recipient_list=[user.email])
    except (smtplib.SMTPException, OSError):
        logger.exception("Could not send %s to user %s.", template, user.pk)


def _link(route: str, user: User, token: str) -> str:
    uid = urlsafe_base64_encode(force_bytes(user.pk))
    path = reverse(route, kwargs={"uidb64": uid, "token": token})
    return settings.PUBLIC_BASE_URL.rstrip("/") + path
