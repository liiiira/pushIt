"""The OAuth round trip of connect and reconnect (docs/API.md §4.2).

An attempt lives in the cache for ten minutes, keyed by its state, and works
once. The server keeps the PKCE verifier and the exact redirect_uri, which
the platform needs again when the code is exchanged.
"""

import base64
import datetime as dt
import hashlib
import secrets
from dataclasses import asdict, dataclass

from django.conf import settings
from django.core.cache import cache

ATTEMPT_LIFETIME = dt.timedelta(minutes=10)


@dataclass(frozen=True)
class Attempt:
    user_id: str
    platform: str
    redirect_uri: str
    code_verifier: str

    @property
    def code_challenge(self) -> str:
        """PKCE S256 of the verifier."""
        digest = hashlib.sha256(self.code_verifier.encode()).digest()
        return base64.urlsafe_b64encode(digest).rstrip(b"=").decode()


def start(*, user_id: str, platform: str) -> str:
    """Keeps a new attempt and returns its state."""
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
    return state


def peek(state: str) -> Attempt | None:
    """The attempt, still usable afterwards (the consent page)."""
    data = cache.get(_key(state))
    return None if data is None else Attempt(**data)


def take(state: str) -> Attempt | None:
    """The attempt, used up: of two callbacks racing on one state, one wins."""
    key = _key(state)
    data = cache.get(key)
    if data is None or not cache.delete(key):
        return None
    return Attempt(**data)


def redirect_uri_for(platform: str) -> str:
    """Where the platform sends the creator back. A setting, never the request
    host: each platform accepts only the exact URI registered with it."""
    base = settings.OAUTH_REDIRECT_BASE_URL.rstrip("/")
    return f"{base}/oauth/{platform}/callback"


def _key(state: str) -> str:
    return f"accounts:oauth:{state}"
