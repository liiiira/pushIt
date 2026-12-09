"""The OAuth round trip of connect and reconnect (docs/API.md §4.2).

An attempt lives in the cache for ten minutes, keyed by its state, and works
once. The server keeps the PKCE verifier and the exact redirect_uri, which
the platform needs again when the code is exchanged.

The callback has no signed-in caller: whoever started an attempt knows its
state and could send the consent link to someone else. So the callback links
nothing. It keeps the code under a new one-time result, which only the device
that approved ever sees, and the signed-in app finishes the connection with it.
"""

import datetime as dt
import secrets
from dataclasses import asdict, dataclass

from django.conf import settings
from django.core.cache import cache

from pushit.platforms.pkce import pkce_challenge

ATTEMPT_LIFETIME = dt.timedelta(minutes=10)
RESULT_LIFETIME = dt.timedelta(minutes=5)


@dataclass(frozen=True)
class Attempt:
    user_id: str
    platform: str
    redirect_uri: str
    code_verifier: str

    @property
    def code_challenge(self) -> str:
        """PKCE S256 of the verifier."""
        return pkce_challenge(self.code_verifier)


def start(*, user_id: str, platform: str) -> tuple[str, Attempt]:
    """Keeps a new attempt; returns its state and the attempt itself, which
    the caller uses without reading it back from the cache."""
    state = secrets.token_urlsafe(32)
    attempt = Attempt(
        user_id=user_id,
        platform=platform,
        redirect_uri=redirect_uri_for(platform),
        code_verifier=secrets.token_urlsafe(64),
    )
    cache.set(
        _key(state), asdict(attempt), timeout=int(ATTEMPT_LIFETIME.total_seconds())
    )
    return state, attempt


def peek(state: str) -> Attempt | None:
    """The attempt, still usable afterwards (the consent page)."""
    data = cache.get(_key(state))
    return None if data is None else Attempt(**data)


def take(state: str) -> Attempt | None:
    """The attempt, used up: of two callbacks racing on one state, one wins."""
    data = _take(_key(state))
    return None if data is None else Attempt(**data)


def hand_back(attempt: Attempt, code: str) -> str:
    """Keeps the approved attempt and its code; returns the result the browser
    carries back into the app."""
    result = secrets.token_urlsafe(32)
    cache.set(
        _result_key(result),
        asdict(attempt) | {"code": code},
        timeout=int(RESULT_LIFETIME.total_seconds()),
    )
    return result


def take_result(result: str) -> tuple[Attempt, str] | None:
    """The approved attempt and its code, used up."""
    data = _take(_result_key(result))
    if data is None:
        return None
    code = data.pop("code")
    return Attempt(**data), code


def redirect_uri_for(platform: str) -> str:
    """Where the platform sends the creator back. A setting, never the request
    host: each platform accepts only the exact URI registered with it."""
    base = settings.OAUTH_REDIRECT_BASE_URL.rstrip("/")
    return f"{base}/oauth/{platform}/callback"


def _take(key: str) -> dict | None:
    """Of two requests racing on one key, only the one whose delete succeeds
    gets the value."""
    data = cache.get(key)
    if data is None or not cache.delete(key):
        return None
    return data


def _key(state: str) -> str:
    return f"accounts:oauth:{state}"


def _result_key(result: str) -> str:
    return f"accounts:oauth-result:{result}"
