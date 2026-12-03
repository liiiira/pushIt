"""Billing's answers to users' signals: users cannot import billing."""

from typing import Any

from django.dispatch import receiver

from pushit.billing import services
from pushit.users.signals import email_verified, user_joined


@receiver(user_joined, dispatch_uid="billing-join-with-code")
def _join_with_code(user: Any, referral_code: str = "", **_: Any) -> None:
    if referral_code:
        services.join_with_code(user, referral_code)


@receiver(email_verified, dispatch_uid="billing-credit-referral")
def _credit_referral(user: Any, **_: Any) -> None:
    services.credit_referral(user)
