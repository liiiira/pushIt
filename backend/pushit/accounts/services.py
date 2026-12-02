"""Accounts' seam for other apps (docs/PLAN.md §Cross-agent seams)."""

import datetime as dt
from dataclasses import dataclass

from django.db import models
from django.utils import timezone

from pushit.accounts.models import ConnectedAccount
from pushit.core.choices import AccountMode
from pushit.core.errors import ValidationFailed

# The server owns this threshold; the app shows what it is sent (docs/API.md §4.2).
EXPIRING_SOON_WITHIN = dt.timedelta(days=7)


class AccountHealth(models.TextChoices):
    """lib/domain/enums/account_health.dart."""

    CONNECTED = "connected"
    EXPIRING_SOON = "expiringSoon"
    EXPIRED = "expired"


@dataclass(frozen=True)
class Credentials:
    """What an adapter needs to act on the platform; never sent to the app (R7)."""

    access_token: str
    refresh_token: str | None
    expires_at: dt.datetime | None


def credentials_for(account: ConnectedAccount) -> Credentials:
    """The tokens to publish with on this account.

    Raises ValidationFailed for an assisted account or one never signed in.
    Refreshing tokens before they expire arrives with the accounts slice (A3).
    """
    if account.mode != AccountMode.AUTOMATIC or not account.access_token:
        message = "This account has no sign-in to publish with."
        raise ValidationFailed(message)
    return Credentials(
        access_token=account.access_token,
        refresh_token=account.refresh_token,
        expires_at=account.sign_in_expires_at,
    )


def health_of(account: ConnectedAccount, now: dt.datetime | None = None) -> str:
    """Connected, expiring soon (within 7 days) or expired, from the sign-in expiry.

    An expired account fails its automatic targets with signInExpired.
    """
    expires_at = account.sign_in_expires_at
    if expires_at is None:
        return AccountHealth.CONNECTED
    left = expires_at - (now or timezone.now())
    if left <= dt.timedelta(0):
        return AccountHealth.EXPIRED
    if left <= EXPIRING_SOON_WITHIN:
        return AccountHealth.EXPIRING_SOON
    return AccountHealth.CONNECTED
