"""Keeping automatic sign-ins alive, and reminding when that fails (spec F2).

One path renews a sign-in, for the hourly task and for publishing alike, under
the account's row lock: a platform that rotates refresh tokens accepts each
one once, so two renewals racing on one token would end the sign-in.
"""

import datetime as dt
import logging
import uuid

from django.db import transaction
from django.utils import timezone

from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import (
    EXPIRING_SOON_WITHIN,
    credentials_for,
    health_of,
)
from pushit.activity.choices import ActivityKind
from pushit.activity.services import record_and_notify
from pushit.core.choices import AccountMode, Platform
from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.registry import adapter_for

logger = logging.getLogger(__name__)

# Before the app shows a sign-in as expiring soon (7 days), so a sign-in that
# renews never does.
RENEW_AHEAD = dt.timedelta(days=8)
# Before a call, an access token that ends first is renewed this long ahead:
# a call takes minutes at most, the upload of a large video.
ACCESS_RENEWED_AHEAD = dt.timedelta(minutes=15)

# Worth another try at the next run; any other refusal ends the sign-in.
_TRANSIENT = frozenset({TargetFailureReason.NETWORK, TargetFailureReason.UNKNOWN})


def fresh_credentials_for(account_id: uuid.UUID) -> Credentials:
    """What to publish with: renewed first when due, waiting for a renewal
    already running. Raises ValidationFailed for an account without sign-in."""
    with transaction.atomic():
        account = ConnectedAccount.objects.select_for_update().get(pk=account_id)
        _renew_if_due(account, for_a_call=True)
        return credentials_for(account)


def check_refused_sign_in(account_id: uuid.UUID, refused: Credentials) -> bool:
    """Called when a platform refuses these credentials as signed out. Renews
    the sign-in, or ends it here too, whatever its known end. True when it may
    still work: renewed now, replaced since that call began, or not known, as
    the platform could not be asked."""
    with transaction.atomic():
        account = (
            ConnectedAccount.objects.select_for_update().filter(pk=account_id).first()
        )
        if account is None or not account.access_token:
            return False
        if account.access_token != refused.access_token:
            return True
        if account.refresh_token:
            _renew(account)
        else:
            _end_sign_in(account)
        return health_of(account) != AccountHealth.EXPIRED


def renew_due_sign_ins() -> None:
    """Renews every sign-in that ends within RENEW_AHEAD and can be renewed."""
    due = ConnectedAccount.objects.filter(
        mode=AccountMode.AUTOMATIC,
        refresh_token__isnull=False,
        sign_in_expires_at__lt=timezone.now() + RENEW_AHEAD,
    ).values_list("pk", flat=True)
    for account_id in list(due):
        with transaction.atomic():
            # One that publishing is renewing right now is left to it.
            account = (
                ConnectedAccount.objects.select_for_update(skip_locked=True)
                .filter(pk=account_id)
                .first()
            )
            if account is not None:
                _renew_if_due(account)


def remind_to_reconnect() -> None:
    """Puts reconnectNeeded on the activity screen, with a push, once per
    sign-in that ends within 7 days or has ended."""
    ending = ConnectedAccount.objects.filter(
        mode=AccountMode.AUTOMATIC,
        sign_in_expires_at__lte=timezone.now() + EXPIRING_SOON_WITHIN,
    ).values_list("pk", flat=True)
    for account_id in list(ending):
        with transaction.atomic():
            # Read again under the lock: two runs that overlap (a slow run, a
            # second scheduler) must not both remind about one sign-in.
            account = (
                ConnectedAccount.objects.select_for_update(
                    skip_locked=True, of=("self",)
                )
                .select_related("user")
                .filter(pk=account_id)
                .first()
            )
            if account is None or account.reminded_expiry == account.sign_in_expires_at:
                continue
            record_and_notify(
                account.user, ActivityKind.RECONNECT_NEEDED, platform=account.platform
            )
            account.reminded_expiry = account.sign_in_expires_at
            account.save(update_fields=["reminded_expiry"])


def _renew_if_due(account: ConnectedAccount, *, for_a_call: bool = False) -> None:
    """Called with the row locked. Due-ness is read again here: another
    holder of the lock may have renewed it meanwhile. Before a call, an
    access token that ends before the sign-in is renewed too (Bluesky's)."""
    if (
        account.mode != AccountMode.AUTOMATIC
        or not account.access_token
        or not account.refresh_token
        or account.sign_in_expires_at is None
    ):
        return
    now = timezone.now()
    access_ends = account.access_expires_at
    if account.sign_in_expires_at < now + RENEW_AHEAD or (
        for_a_call
        and access_ends is not None
        and access_ends < now + ACCESS_RENEWED_AHEAD
    ):
        _renew(account)


def _renew(account: ConnectedAccount) -> None:
    """Called with the row locked, on an account with a refresh token."""
    try:
        renewed = adapter_for(Platform(account.platform)).refresh(
            credentials_for(account)
        )
    except PlatformError as error:
        if error.reason in _TRANSIENT:
            logger.info("Renewing account %s failed for now: %s", account.pk, error)
            return
        logger.info(
            "%s refused to renew account %s: %s", account.platform, account.pk, error
        )
        _end_sign_in(account)
        return
    account.access_token = renewed.access_token
    # Some platforms keep the refresh token and send none back.
    account.refresh_token = renewed.refresh_token or account.refresh_token
    account.sign_in_expires_at = renewed.expires_at
    account.access_expires_at = renewed.access_expires_at
    account.save(
        update_fields=[
            "access_token",
            "refresh_token",
            "sign_in_expires_at",
            "access_expires_at",
        ]
    )


def _end_sign_in(account: ConnectedAccount) -> None:
    """The account shows as expired from now on, and remind_to_reconnect
    tells the creator."""
    now = timezone.now()
    account.refresh_token = None
    account.sign_in_expires_at = min(account.sign_in_expires_at or now, now)
    account.save(update_fields=["refresh_token", "sign_in_expires_at"])
