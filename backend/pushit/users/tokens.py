"""One-time tokens in email links: verifying an email address."""

from django.contrib.auth.tokens import PasswordResetTokenGenerator

from pushit.users.models import User


class EmailVerificationTokenGenerator(PasswordResetTokenGenerator):
    """One-use links: the hash covers the flag the link sets, and the email."""

    key_salt = "pushit.users.EmailVerificationTokenGenerator"

    def _make_hash_value(self, user: User, timestamp: int) -> str:
        return f"{user.pk}{user.email}{user.is_email_verified}{timestamp}"


email_verification_token = EmailVerificationTokenGenerator()
