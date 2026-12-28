"""Stands in for a platform without a real adapter, in tests and local runs.

It behaves like a platform, not like a mock:
- its posts live in Redis (SANDBOX_REDIS_URL), so the API and the workers
  see the same ones
- publishing twice creates two posts, as on a real platform
- a token it revoked, or replaced on refresh, is refused as signInExpired;
  one it never issued still works, so tests can make up their own
- it enforces the capability table

PUSHIT_SANDBOX_FAILURES injects failures, as platform:call:reason items separated
by commas, for example ``youtube:publish:network``. The calls are the adapter's
methods, plus ``publish_answer``: the post is made, then the answer is lost.
"""

import datetime as dt
import functools
import json
import os
import uuid
import zlib
from urllib.parse import urlencode

import redis
from django.conf import settings
from django.utils import timezone

from pushit.core.choices import Platform
from pushit.platforms.adapter import (
    Connection,
    Credentials,
    PlatformError,
    PublishRequest,
    RemotePost,
    RemoteStats,
    TikTokCreator,
)
from pushit.platforms.capabilities import PlatformCapability, capability_of
from pushit.platforms.choices import (
    DeleteMethod,
    EditableField,
    RemoteStatus,
    TargetFailureReason,
    TikTokPrivacy,
)
from pushit.platforms.pkce import pkce_challenge

FAILURES_VARIABLE = "PUSHIT_SANDBOX_FAILURES"
# The tokens revoked or replaced, on every platform: random, so never shared.
DEAD_TOKENS_KEY = "sandbox:dead-tokens"

_SIGN_IN_LASTS = dt.timedelta(days=60)
_POSTS_LAST = dt.timedelta(days=30)
_CODE_PREFIX = "sandbox-"


class SandboxAdapter:
    revoking_ends_every_sign_in = False

    def __init__(self, platform: Platform) -> None:
        self._platform = platform

    @property
    def capabilities(self) -> PlatformCapability:
        return capability_of(self._platform)

    def authorization_url(
        self, *, state: str, redirect_uri: str, code_challenge: str
    ) -> str:
        """Approves at once: the redirect itself, with the code."""
        query = urlencode({"code": f"{_CODE_PREFIX}{code_challenge}", "state": state})
        return f"{redirect_uri}?{query}"

    def exchange_code(
        self,
        *,
        code: str,
        redirect_uri: str,
        code_verifier: str,
    ) -> Connection:
        self._fail_if_asked("exchange_code")
        if code != f"{_CODE_PREFIX}{pkce_challenge(code_verifier)}":
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM)
        return Connection(
            handle=f"@sandbox_{self._platform.value}",
            label=f"Sandbox {self._platform.label}",
            account_type="creator",
            credentials=_new_credentials(),
        )

    def refresh(self, credentials: Credentials) -> Credentials:
        self._fail_if_asked("refresh")
        if credentials.refresh_token is None or _is_dead(credentials.refresh_token):
            raise PlatformError(TargetFailureReason.SIGN_IN_EXPIRED)
        _kill(credentials)
        return _new_credentials()

    def revoke(self, credentials: Credentials) -> None:
        """Revoking a dead token again is harmless, as RFC 7009 has it."""
        self._fail_if_asked("revoke")
        _kill(credentials)

    def creator(self, credentials: Credentials) -> TikTokCreator:
        """An account that may post anything, as an audited app's would."""
        self._fail_if_asked("creator")
        _require_signed_in(credentials)
        return TikTokCreator(
            username=f"sandbox_{self._platform.value}",
            nickname=f"Sandbox {self._platform.label}",
            privacy_options=tuple(TikTokPrivacy),
            comments_off=False,
            duet_off=False,
            stitch_off=False,
            max_duration=dt.timedelta(minutes=10),
        )

    def publish(
        self,
        credentials: Credentials,
        request: PublishRequest,
    ) -> RemotePost:
        self._fail_if_asked("publish")
        _require_signed_in(credentials)
        post_id = f"sandbox-{uuid.uuid4()}"
        self._save(post_id, {"reference": request.reference, "published": False})
        key = self._reference_key(request.reference)
        _redis().rpush(key, post_id)
        _redis().expire(key, _POSTS_LAST)
        self._fail_if_asked("publish_answer")
        return RemotePost(post_id, RemoteStatus.PROCESSING)

    def status(
        self,
        credentials: Credentials,
        post_id: str,
    ) -> RemotePost:
        """The first look at a post finds it published."""
        self._fail_if_asked("status")
        _require_signed_in(credentials)
        post = self._load(post_id)
        if post is None:
            return RemotePost(post_id, RemoteStatus.REMOVED)
        if not post["published"]:
            self._save(post_id, {**post, "published": True})
        return self._published(post_id, post)

    def exists(
        self,
        credentials: Credentials,
        request: PublishRequest,
    ) -> RemotePost | None:
        self._fail_if_asked("exists")
        _require_signed_in(credentials)
        for post_id in self._ids(request.reference):
            if post := self._load(post_id):
                if post["published"]:
                    return self._published(post_id, post)
                return RemotePost(post_id, RemoteStatus.PROCESSING)
        return None

    def edit(
        self,
        credentials: Credentials,
        post_id: str,
        *,
        title: str | None,
        caption: str | None,
    ) -> None:
        self._fail_if_asked("edit")
        _require_signed_in(credentials)
        asked = {
            field
            for field, value in (
                (EditableField.TITLE, title),
                (EditableField.CAPTION, caption),
            )
            if value is not None
        }
        if self._load(post_id) is None or not (
            asked <= self.capabilities.editable_fields
        ):
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM)

    def delete(
        self,
        credentials: Credentials,
        post_id: str,
    ) -> None:
        self._fail_if_asked("delete")
        _require_signed_in(credentials)
        if self.capabilities.delete_method == DeleteMethod.ASSISTED:
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM)
        _redis().delete(self._post_key(post_id))

    def stats(
        self,
        credentials: Credentials,
        post_id: str,
    ) -> RemoteStats:
        """Numbers made from the post's id, so they never change."""
        self._fail_if_asked("stats")
        _require_signed_in(credentials)
        views = zlib.crc32(post_id.encode()) % 10_000
        return RemoteStats(views=views, likes=views // 8, comments=views // 100)

    def count(self, reference: str) -> int:
        """For tests: how many posts this reference has on the platform."""
        return sum(self._load(post_id) is not None for post_id in self._ids(reference))

    def _published(self, post_id: str, post: dict) -> RemotePost:
        url = f"https://example.com/{self._platform.value}/{post['reference']}"
        return RemotePost(post_id, RemoteStatus.PUBLISHED, url)

    def _post_key(self, post_id: str) -> str:
        return f"sandbox:{self._platform.value}:post:{post_id}"

    def _reference_key(self, reference: str) -> str:
        return f"sandbox:{self._platform.value}:reference:{reference}"

    def _ids(self, reference: str) -> list[str]:
        return _redis().lrange(self._reference_key(reference), 0, -1)

    def _load(self, post_id: str) -> dict | None:
        saved = _redis().get(self._post_key(post_id))
        return None if saved is None else json.loads(saved)

    def _save(self, post_id: str, post: dict) -> None:
        _redis().set(self._post_key(post_id), json.dumps(post), ex=_POSTS_LAST)

    def _fail_if_asked(self, call: str) -> None:
        for item in filter(None, os.environ.get(FAILURES_VARIABLE, "").split(",")):
            platform, failing_call, reason = _parse_failure(item)
            if (platform, failing_call) == (self._platform, call):
                raise PlatformError(reason, "Injected by the sandbox.")


def _parse_failure(item: str) -> tuple[Platform, str, TargetFailureReason]:
    try:
        platform, call, reason = item.strip().split(":")
        return Platform(platform), call, TargetFailureReason(reason)
    except ValueError as error:
        message = f"{FAILURES_VARIABLE}: expected platform:call:reason, got {item!r}"
        raise ValueError(message) from error


def _require_signed_in(credentials: Credentials) -> None:
    if _is_dead(credentials.access_token):
        message = "The sandbox revoked or replaced this token."
        raise PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)


def _kill(credentials: Credentials) -> None:
    tokens = [credentials.access_token, credentials.refresh_token]
    _redis().sadd(DEAD_TOKENS_KEY, *filter(None, tokens))
    _redis().expire(DEAD_TOKENS_KEY, _SIGN_IN_LASTS)


def _is_dead(token: str) -> bool:
    return bool(_redis().sismember(DEAD_TOKENS_KEY, token))


def _new_credentials() -> Credentials:
    return Credentials(
        access_token=f"sandbox-access-{uuid.uuid4()}",
        refresh_token=f"sandbox-refresh-{uuid.uuid4()}",
        expires_at=timezone.now() + _SIGN_IN_LASTS,
    )


@functools.cache
def _redis() -> redis.Redis:
    return redis.Redis.from_url(settings.SANDBOX_REDIS_URL, decode_responses=True)
