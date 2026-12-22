"""Connecting, reconnecting and disconnecting platform accounts (spec F2,
docs/API.md §4.2), and the accounts' seam for other apps: credentials_for,
health_of. Views stay thin; the rules are here."""

import datetime as dt
import logging
import uuid
from dataclasses import dataclass
from urllib.parse import urlencode

from django.conf import settings
from django.db import transaction
from django.db.models import QuerySet
from django.utils import timezone

from pushit.accounts import oauth
from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.billing import services as billing
from pushit.billing.choices import PlanTier
from pushit.billing.plans import is_account_limit_reached
from pushit.billing.services import Usage, entitlements_for
from pushit.core.choices import AccountMode, Platform
from pushit.core.errors import LimitReached, NotFound, ValidationFailed
from pushit.platforms.adapter import (
    Connection,
    Credentials,
    PasswordSignIn,
    PlatformError,
)
from pushit.platforms.registry import (
    adapter_for,
    has_our_consent_page,
    is_available,
)
from pushit.users.models import User

logger = logging.getLogger(__name__)

# Where the browser sends the creator back to the app (flutter_web_auth_2).
APP_RETURN = "pushit://oauth"
# The server owns this threshold; the app shows what it is sent (docs/API.md §4.2).
EXPIRING_SOON_WITHIN = dt.timedelta(days=7)


@dataclass(frozen=True)
class Started:
    """An automatic connection waiting for the creator in the browser."""

    authorization_url: str


def connect(
    user: User, platform: Platform, mode: AccountMode
) -> Started | ConnectedAccount:
    check_can_connect(user, platform, mode)
    if mode == AccountMode.ASSISTED:
        return _connect_assisted(user, platform)
    state, attempt = oauth.start(user_id=str(user.pk), platform=platform)
    return Started(authorization_url(state, attempt))


def reconnect(user: User, account_id: uuid.UUID) -> Started:
    account = account_of(user, account_id)
    if account.mode != AccountMode.AUTOMATIC:
        message = "An assisted account has no sign-in to renew."
        raise ValidationFailed(message, fields={"id": ["assisted"]})
    _require_available(Platform(account.platform))
    # One account per platform (v1): the callback finds this one again.
    state, attempt = oauth.start(user_id=str(user.pk), platform=account.platform)
    return Started(authorization_url(state, attempt))


def disconnect(user: User, account_id: uuid.UUID) -> None:
    """Deletes the account; its tokens are revoked once the delete commits."""
    account_of(user, account_id).delete()


def check_can_connect(user: User, platform: Platform, mode: AccountMode) -> None:
    """In this order, so a request that can never work is not sold a plan:
    a platform with no adapter here, the mode the platform allows, then a paid
    plan (X), then the account limit (other platforms only, expired ones
    included: the same platform reconnects).
    """
    _require_available(platform)
    capability = adapter_for(platform).capabilities
    if (
        mode == AccountMode.AUTOMATIC
        and capability.publish_method != AccountMode.AUTOMATIC
    ):
        message = f"{platform.label} connects in assisted mode only."
        raise ValidationFailed(message, fields={"mode": ["not_supported"]})
    plan = entitlements_for(user)
    if capability.requires_paid_plan and plan.tier == PlanTier.FREE:
        message = f"{platform.label} needs a paid plan."
        raise LimitReached(message)
    others = user.connected_accounts.exclude(platform=platform).count()
    if is_account_limit_reached(plan, connected_accounts=others):
        message = "The plan's account limit is reached."
        raise LimitReached(message)


def come_back(*, platform: str, state: str, code: str | None, error: str | None) -> str:
    """The callback: the app's return link, with a one-time result for
    [finish], or an error code (denied, expired). It links nothing itself."""
    attempt = oauth.take(state)
    if attempt is None or attempt.platform != platform:
        return _back(error="expired")
    if error or not code:
        return _back(error="denied")
    return _back(result=oauth.hand_back(attempt, code))


def finish(user: User, result: str) -> ConnectedAccount:
    """Connects the account the creator approved, for the creator who started
    it only. The limit is checked again: it may have been reached meanwhile."""
    taken = oauth.take_result(result)
    if taken is None or taken[0].user_id != str(user.pk):
        message = "This sign-in expired. Try again."
        raise ValidationFailed(message, fields={"result": ["expired"]})
    attempt, code = taken
    platform = Platform(attempt.platform)
    check_can_connect(user, platform, AccountMode.AUTOMATIC)
    try:
        connection = adapter_for(platform).exchange_code(
            code=code,
            redirect_uri=attempt.redirect_uri,
            code_verifier=attempt.code_verifier,
        )
    except PlatformError as error:
        logger.info("%s refused the code for user %s: %s", platform, user.pk, error)
        message = f"{platform.label} refused the sign-in."
        raise ValidationFailed(message, fields={"result": ["rejected"]}) from error
    try:
        with transaction.atomic():
            locked = User.objects.select_for_update().get(pk=user.pk)
            check_can_connect(locked, platform, AccountMode.AUTOMATIC)
            return _save_automatic(locked, platform, connection)
    except LimitReached:
        # Another connection won the race: these tokens are never used.
        _revoke_now(platform, connection.credentials)
        raise


def authorization_url(state: str, attempt: oauth.Attempt) -> str:
    """Where the app opens the browser: the platform's page, or, for the
    sandbox, a consent page with Approve and Deny."""
    if has_our_consent_page(Platform(attempt.platform)):
        base = settings.OAUTH_REDIRECT_BASE_URL.rstrip("/")
        return f"{base}/oauth/sandbox/consent?{urlencode({'state': state})}"
    return platform_authorization_url(state, attempt)


def platform_authorization_url(state: str, attempt: oauth.Attempt) -> str:
    return adapter_for(Platform(attempt.platform)).authorization_url(
        state=state,
        redirect_uri=attempt.redirect_uri,
        code_challenge=attempt.code_challenge,
    )


def password_sign_in(platform: str) -> PasswordSignIn | None:
    """The adapter, where the creator signs in on pushIt's own page instead
    of the platform's (Bluesky's app password)."""
    if platform not in Platform.values or not is_available(Platform(platform)):
        return None
    adapter = adapter_for(Platform(platform))
    return adapter if isinstance(adapter, PasswordSignIn) else None


def usage_of(user: User) -> Usage:
    """docs/API.md §4.3. Every account counts, expired ones included, as
    the account limit counts them."""
    return billing.usage_of(user, connected_accounts=user.connected_accounts.count())


def accounts_of(user: User) -> QuerySet[ConnectedAccount]:
    """In the order they were connected."""
    return user.connected_accounts.order_by("created_at")


def account_of(user: User, account_id: uuid.UUID) -> ConnectedAccount:
    account = user.connected_accounts.filter(pk=account_id).first()
    if account is None:
        message = "No such account."
        raise NotFound(message)
    return account


def revoke_later(
    platform: str, access_token: str | None, refresh_token: str | None
) -> None:
    """Revokes the tokens once the transaction commits. A platform outage is
    logged and never blocks a disconnection or a deletion."""
    if not access_token:
        return
    credentials = Credentials(
        access_token=access_token, refresh_token=refresh_token, expires_at=None
    )
    transaction.on_commit(lambda: _revoke_now(Platform(platform), credentials))


def credentials_for(account: ConnectedAccount) -> Credentials:
    """The tokens to publish with on this account.

    Raises ValidationFailed for an assisted account or one never signed in.
    To publish, use renewal.fresh_credentials_for, which renews them first
    when they end soon.
    """
    if account.mode != AccountMode.AUTOMATIC or not account.access_token:
        message = "This account has no sign-in to publish with."
        raise ValidationFailed(message, fields={"account": ["no_sign_in"]})
    return Credentials(
        access_token=account.access_token,
        refresh_token=account.refresh_token,
        expires_at=account.sign_in_expires_at,
        access_expires_at=account.access_expires_at,
    )


def health_of(
    account: ConnectedAccount, now: dt.datetime | None = None
) -> AccountHealth:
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


def _revoke_now(platform: Platform, credentials: Credentials) -> None:
    try:
        adapter_for(platform).revoke(credentials)
    except PlatformError as error:
        logger.warning("Could not revoke a %s token: %s", platform, error)


def _require_available(platform: Platform) -> None:
    if not is_available(platform):
        message = f"{platform.label} is not available yet."
        raise ValidationFailed(message, fields={"platform": ["unavailable"]})


def _connect_assisted(user: User, platform: Platform) -> ConnectedAccount:
    with transaction.atomic():
        account = _account_to_replace(user, platform)
        revoke_later(platform, account.access_token, account.refresh_token)
        account.mode = AccountMode.ASSISTED
        account.handle = ""
        account.label = account.label or platform.label
        account.account_type = account.account_type or ""
        account.access_token = None
        account.refresh_token = None
        account.sign_in_expires_at = None
        account.access_expires_at = None
        account.save()
    return account


def _save_automatic(
    user: User, platform: Platform, connection: Connection
) -> ConnectedAccount:
    account = _account_to_replace(user, platform)
    if not adapter_for(platform).revoking_ends_every_sign_in:
        # Where it does, the sign-in just made would end with the old one.
        revoke_later(platform, account.access_token, account.refresh_token)
    credentials = connection.credentials
    account.mode = AccountMode.AUTOMATIC
    account.handle = connection.handle
    account.label = connection.label
    account.account_type = connection.account_type
    account.access_token = credentials.access_token
    account.refresh_token = credentials.refresh_token
    account.sign_in_expires_at = credentials.expires_at
    account.access_expires_at = credentials.access_expires_at
    account.save()
    return account


def _account_to_replace(user: User, platform: Platform) -> ConnectedAccount:
    """One account per platform (v1): connecting again replaces it. A new one
    has no tokens."""
    account = ConnectedAccount.objects.filter(user=user, platform=platform).first()
    return account or ConnectedAccount(user=user, platform=platform)


def _back(**query: str) -> str:
    return f"{APP_RETURN}?{urlencode(query)}"
