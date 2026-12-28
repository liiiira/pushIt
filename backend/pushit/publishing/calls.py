"""What every call to a platform needs: the account's credentials, and when
to try again."""

import datetime as dt
from dataclasses import dataclass

from django.utils import timezone

from pushit.accounts.renewal import check_refused_sign_in, fresh_credentials_for
from pushit.core.errors import ValidationFailed
from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.posts.models import PostTarget

# Calls per target (publish) or step (delete).
MAX_ATTEMPTS = 3


@dataclass(frozen=True)
class Retry:
    """Try the call again after this long."""

    after: dt.timedelta


def after_refusal(
    target: PostTarget, credentials: Credentials, error: PlatformError, attempts: int
) -> Retry | None:
    """When to make a failed call again; None when the error, or the last
    attempt, is final. A network error is tried again a minute later per
    attempt made; a refused sign-in in a minute, if it still works."""
    signed_in = check_sign_in(target, credentials, error)
    if attempts >= MAX_ATTEMPTS:
        return None
    if error.reason == TargetFailureReason.NETWORK:
        return Retry(after=dt.timedelta(minutes=attempts))
    return Retry(after=dt.timedelta(minutes=1)) if signed_in else None


def check_sign_in(
    target: PostTarget, credentials: Credentials, error: PlatformError
) -> bool:
    """After an error that says the sign-in has ended: renews it, or ends it
    here too, so the account shows as expired (accounts.renewal). True when it
    may still work and the call is worth making again; False for any other
    error, which says nothing about the sign-in."""
    if error.reason != TargetFailureReason.SIGN_IN_EXPIRED or not target.account_id:
        return False
    return check_refused_sign_in(target.account_id, credentials)


def credentials_of(target: PostTarget) -> Credentials | None:
    """None when the account is gone or its sign-in has ended."""
    if target.account_id is None:
        return None
    try:
        credentials = fresh_credentials_for(target.account_id)
    except ValidationFailed:
        return None
    if credentials.expires_at is not None and credentials.expires_at <= timezone.now():
        return None
    return credentials
