"""Connecting, reconnecting and disconnecting platform accounts (spec F2,
docs/API.md §4.2). Views stay thin; the rules are here."""

import logging
from dataclasses import dataclass
from urllib.parse import urlencode

from django.conf import settings
from django.db import transaction

from pushit.accounts import oauth
from pushit.accounts.models import ConnectedAccount
from pushit.billing.plans import PlanTier, is_account_limit_reached
from pushit.billing.services import entitlements_for
from pushit.core.choices import AccountMode, Platform
from pushit.core.errors import LimitReached, NotFound, ValidationFailed
from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.registry import adapter_for
from pushit.platforms.sandbox import SandboxAdapter
from pushit.users.models import User

logger = logging.getLogger(__name__)

# Where the browser sends the creator back to the app (flutter_web_auth_2).
APP_RETURN = "pushit://oauth"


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
    state = oauth.start(user_id=str(user.pk), platform=platform)
    return Started(authorization_url(state))


def reconnect(user: User, account_id: str) -> Started:
    account = account_of(user, account_id)
    if account.mode != AccountMode.AUTOMATIC:
        message = "An assisted account has no sign-in to renew."
        raise ValidationFailed(message)
    # One account per platform (v1): the callback finds this one again.
    state = oauth.start(user_id=str(user.pk), platform=account.platform)
    return Started(authorization_url(state))


def disconnect(user: User, account_id: str) -> None:
    """Deletes the account; its tokens are revoked once the delete commits."""
    account_of(user, account_id).delete()


def check_can_connect(user: User, platform: Platform, mode: AccountMode) -> None:
    """In this order, so a request that can never work is not sold a plan:
    the mode the platform allows, then a paid plan (X), then the account limit
    (other platforms only, expired ones included: the same platform reconnects).
    """
    capability = adapter_for(platform).capabilities
    if (
        mode == AccountMode.AUTOMATIC
        and capability.publish_method != AccountMode.AUTOMATIC
    ):
        message = f"{platform.label} is assisted only for now."
        raise ValidationFailed(message, fields={"mode": ["not_supported"]})
    plan = entitlements_for(user)
    if capability.requires_paid_plan and plan.tier == PlanTier.FREE:
        message = f"{platform.label} needs a paid plan."
        raise LimitReached(message)
    others = user.connected_accounts.exclude(platform=platform).count()
    if is_account_limit_reached(plan, connected_accounts=others):
        message = "The plan's account limit is reached."
        raise LimitReached(message)


def complete(*, platform: str, state: str, code: str | None, error: str | None) -> str:
    """The callback: the app's return link, with the account or an error code
    (denied, expired, rejected, limit)."""
    attempt = oauth.take(state)
    if attempt is None or attempt.platform != platform:
        return _back(error="expired")
    if error or not code:
        return _back(error="denied")
    the_platform = Platform(platform)
    try:
        connection = adapter_for(the_platform).exchange_code(
            code=code,
            redirect_uri=attempt.redirect_uri,
            code_verifier=attempt.code_verifier,
        )
    except PlatformError:
        logger.info("%s refused the code for user %s", platform, attempt.user_id)
        return _back(error="rejected")
    with transaction.atomic():
        user = User.objects.select_for_update().filter(pk=attempt.user_id).first()
        if user is None:
            return _back(error="expired")
        try:
            check_can_connect(user, the_platform, AccountMode.AUTOMATIC)
        except LimitReached:
            return _back(error="limit")
        account = _save_automatic(user, the_platform, connection)
    return _back(account_id=str(account.pk))


def authorization_url(state: str) -> str:
    """Where the app opens the browser: the platform's page, or, for the
    sandbox, a consent page with Approve and Deny."""
    attempt = oauth.peek(state)
    adapter = adapter_for(Platform(attempt.platform))
    if isinstance(adapter, SandboxAdapter):
        base = settings.OAUTH_REDIRECT_BASE_URL.rstrip("/")
        return f"{base}/oauth/sandbox/consent?{urlencode({'state': state})}"
    return platform_authorization_url(state)


def platform_authorization_url(state: str) -> str:
    attempt = oauth.peek(state)
    return adapter_for(Platform(attempt.platform)).authorization_url(
        state=state,
        redirect_uri=attempt.redirect_uri,
        code_challenge=attempt.code_challenge,
    )


def account_of(user: User, account_id: str) -> ConnectedAccount:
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

    def revoke() -> None:
        try:
            adapter_for(Platform(platform)).revoke(credentials)
        except PlatformError as error:
            logger.warning("Could not revoke a %s token: %s", platform, error)

    transaction.on_commit(revoke)


def _connect_assisted(user: User, platform: Platform) -> ConnectedAccount:
    with transaction.atomic():
        account = ConnectedAccount.objects.filter(user=user, platform=platform).first()
        if account is None:
            account = ConnectedAccount(user=user, platform=platform)
        else:
            revoke_later(platform, account.access_token, account.refresh_token)
        account.mode = AccountMode.ASSISTED
        account.handle = ""
        account.label = account.label or platform.label
        account.account_type = account.account_type or ""
        account.access_token = None
        account.refresh_token = None
        account.sign_in_expires_at = None
        account.save()
    return account


def _save_automatic(user: User, platform: Platform, connection) -> ConnectedAccount:
    account = ConnectedAccount.objects.filter(user=user, platform=platform).first()
    if account is None:
        account = ConnectedAccount(user=user, platform=platform)
    else:
        revoke_later(platform, account.access_token, account.refresh_token)
    credentials = connection.credentials
    account.mode = AccountMode.AUTOMATIC
    account.handle = connection.handle
    account.label = connection.label
    account.account_type = connection.account_type
    account.access_token = credentials.access_token
    account.refresh_token = credentials.refresh_token
    account.sign_in_expires_at = credentials.expires_at
    account.save()
    return account


def _back(**query: str) -> str:
    return f"{APP_RETURN}?{urlencode(query)}"
