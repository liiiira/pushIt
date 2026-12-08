"""What every call to a platform needs: the account's credentials, and when
to try again."""

import datetime as dt
from dataclasses import dataclass

from django.utils import timezone

from pushit.accounts.renewal import fresh_credentials_for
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


def retry_on_network(error: PlatformError, attempts: int) -> Retry | None:
    """A network error before the last attempt is tried again, a minute later
    per attempt made; any other error, or the last attempt, is final."""
    if error.reason == TargetFailureReason.NETWORK and attempts < MAX_ATTEMPTS:
        return Retry(after=dt.timedelta(minutes=attempts))
    return None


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
