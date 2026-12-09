"""The exact texts of the two emails, link aside (test_email_flows opens it)."""

import pytest
from django.core import mail
from django.template.loader import render_to_string

from pushit.users.emails import send_password_reset, send_verification
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db


def sent_text() -> tuple[str, str]:
    """The one email's subject, and its body with the link as <link>."""
    (message,) = mail.outbox
    link = next(line for line in message.body.splitlines() if "://" in line)
    return message.subject, message.body.replace(link, "<link>")


def test_the_verification_email_says_what_to_do_and_what_if_not_you() -> None:
    send_verification(UserFactory())

    assert sent_text() == (
        "Verify your email for pushIt",
        "Open this link to verify your email:\n<link>\n\n"
        "If you did not create a pushIt account, ignore this email.",
    )


def test_the_reset_email_says_what_to_do_and_what_if_not_you() -> None:
    send_password_reset(UserFactory())

    assert sent_text() == (
        "Reset your pushIt password",
        "Open this link to choose a new password:\n<link>\n\n"
        "If you did not ask for this, ignore this email.",
    )


@pytest.mark.parametrize("template", ["verification", "password_reset"])
def test_the_texts_are_plain_text_not_escaped_html(template: str) -> None:
    link = "https://pushit.example/?a=1&b='2'"

    text = render_to_string(f"users/emails/{template}.txt", {"link": link})

    assert link in text
