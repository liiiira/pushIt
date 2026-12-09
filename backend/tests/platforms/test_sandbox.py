import datetime as dt
import uuid
from collections.abc import Callable, Iterator
from typing import Any
from urllib.parse import parse_qs, urlsplit

import pytest
import time_machine

from pushit.core.choices import Platform
from pushit.platforms import sandbox
from pushit.platforms.adapter import Credentials, PlatformError, PublishRequest
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.pkce import pkce_challenge
from pushit.platforms.registry import adapter_for
from pushit.platforms.sandbox import FAILURES_VARIABLE, SandboxAdapter

NOW = dt.datetime(2026, 11, 12, 15, 48, tzinfo=dt.UTC)
CREDENTIALS = Credentials(access_token="a", refresh_token="r", expires_at=None)
REDIRECT = "https://api.example.com/api/v1/oauth/youtube/callback"


def request(reference: str | None = None) -> PublishRequest:
    return PublishRequest(
        reference=reference or str(uuid.uuid4()),
        video_url="https://storage.example.com/video.mp4",
        caption="First light.",
        title="Morning b-roll",
    )


def approve(adapter: SandboxAdapter, verifier: str) -> dict[str, list[str]]:
    url = adapter.authorization_url(
        state="s1", redirect_uri=REDIRECT, code_challenge=pkce_challenge(verifier)
    )
    assert url.startswith(f"{REDIRECT}?")
    return parse_qs(urlsplit(url).query)


@pytest.fixture
def fresh_redis_client() -> Iterator[None]:
    """The sandbox keeps one Redis client per process; this test's settings
    get their own, and the next test a new one again."""
    sandbox._redis.cache_clear()
    yield
    sandbox._redis.cache_clear()


@pytest.fixture
def youtube() -> SandboxAdapter:
    return SandboxAdapter(Platform.YOUTUBE)


def test_every_platform_has_an_adapter() -> None:
    for platform in Platform:
        assert adapter_for(platform).capabilities.platform == platform


class TestOAuth:
    @time_machine.travel(NOW, tick=False)
    def test_approving_connects_the_account(self, youtube: SandboxAdapter) -> None:
        query = approve(youtube, "verifier")
        assert query["state"] == ["s1"]

        connection = youtube.exchange_code(
            code=query["code"][0], redirect_uri=REDIRECT, code_verifier="verifier"
        )

        assert connection.handle == "@sandbox_youtube"
        assert connection.label
        assert connection.credentials.refresh_token
        assert connection.credentials.expires_at == NOW + dt.timedelta(days=60)

    def test_a_wrong_code_verifier_is_rejected(self, youtube: SandboxAdapter) -> None:
        code = approve(youtube, "verifier")["code"][0]

        with pytest.raises(PlatformError) as error:
            youtube.exchange_code(
                code=code, redirect_uri=REDIRECT, code_verifier="other"
            )

        assert error.value.reason == TargetFailureReason.REJECTED_BY_PLATFORM

    @time_machine.travel(NOW, tick=False)
    def test_refresh_gives_a_later_expiry(self, youtube: SandboxAdapter) -> None:
        refreshed = youtube.refresh(CREDENTIALS)

        assert refreshed.access_token != CREDENTIALS.access_token
        assert refreshed.expires_at == NOW + dt.timedelta(days=60)

    def test_refresh_without_a_refresh_token_is_signed_out(
        self, youtube: SandboxAdapter
    ) -> None:
        with pytest.raises(PlatformError) as error:
            youtube.refresh(Credentials("a", None, None))

        assert error.value.reason == TargetFailureReason.SIGN_IN_EXPIRED


# Every call that acts with the creator's sign-in.
SIGNED_IN_CALLS: dict[str, Callable[[SandboxAdapter, Credentials], object]] = {
    "publish": lambda adapter, credentials: adapter.publish(credentials, request()),
    "status": lambda adapter, credentials: adapter.status(credentials, "sandbox-p"),
    "exists": lambda adapter, credentials: adapter.exists(credentials, "reference"),
    "edit": lambda adapter, credentials: adapter.edit(
        credentials, "sandbox-p", title=None, caption="Hi"
    ),
    "delete": lambda adapter, credentials: adapter.delete(credentials, "sandbox-p"),
    "stats": lambda adapter, credentials: adapter.stats(credentials, "sandbox-p"),
}


def connected(adapter: SandboxAdapter) -> Credentials:
    query = approve(adapter, "verifier")
    return adapter.exchange_code(
        code=query["code"][0], redirect_uri=REDIRECT, code_verifier="verifier"
    ).credentials


class TestTokens:
    """A token the sandbox revoked or replaced is refused, as a platform
    would; one it never issued (a test's own) still works."""

    @pytest.mark.parametrize("call", SIGNED_IN_CALLS)
    def test_a_revoked_token_is_signed_out(
        self, youtube: SandboxAdapter, call: str
    ) -> None:
        credentials = connected(youtube)
        youtube.revoke(credentials)

        with pytest.raises(PlatformError) as refused:
            SIGNED_IN_CALLS[call](youtube, credentials)

        assert refused.value.reason == TargetFailureReason.SIGN_IN_EXPIRED

    def test_refreshing_replaces_both_old_tokens(self, youtube: SandboxAdapter) -> None:
        old = connected(youtube)
        new = youtube.refresh(old)

        with pytest.raises(PlatformError) as publishing:
            youtube.publish(old, request())
        with pytest.raises(PlatformError) as refreshing:
            youtube.refresh(old)

        assert publishing.value.reason == TargetFailureReason.SIGN_IN_EXPIRED
        assert refreshing.value.reason == TargetFailureReason.SIGN_IN_EXPIRED
        assert youtube.publish(new, request()).status == RemoteStatus.PROCESSING

    def test_revoking_twice_is_harmless(self, youtube: SandboxAdapter) -> None:
        credentials = connected(youtube)
        youtube.revoke(credentials)

        youtube.revoke(credentials)

    def test_a_token_it_never_issued_works(self, youtube: SandboxAdapter) -> None:
        assert youtube.publish(CREDENTIALS, request()).status == RemoteStatus.PROCESSING


class TestPublish:
    def test_a_post_is_processed_then_published(self, youtube: SandboxAdapter) -> None:
        post = youtube.publish(CREDENTIALS, request())
        assert post.status == RemoteStatus.PROCESSING

        published = youtube.status(CREDENTIALS, post.post_id)

        assert published.status == RemoteStatus.PUBLISHED
        assert published.url
        assert published.url.startswith("https://example.com/youtube/")

    def test_exists_finds_a_post_by_reference(self, youtube: SandboxAdapter) -> None:
        sent = request()
        assert youtube.exists(CREDENTIALS, sent.reference) is None

        post = youtube.publish(CREDENTIALS, sent)

        found = youtube.exists(CREDENTIALS, sent.reference)
        assert found is not None
        assert found.post_id == post.post_id

    def test_another_process_sees_the_post(self, youtube: SandboxAdapter) -> None:
        sent = request()
        youtube.publish(CREDENTIALS, sent)

        other = SandboxAdapter(Platform.YOUTUBE)

        assert other.exists(CREDENTIALS, sent.reference) is not None
        assert (
            SandboxAdapter(Platform.BLUESKY).exists(CREDENTIALS, sent.reference) is None
        )

    @pytest.mark.usefixtures("fresh_redis_client")
    def test_its_posts_live_apart_from_the_task_broker(
        self, youtube: SandboxAdapter, settings: Any
    ) -> None:
        settings.CELERY_BROKER_URL = "redis://localhost:1/0"  # nothing listens
        sent = request()

        youtube.publish(CREDENTIALS, sent)

        assert youtube.count(sent.reference) == 1

    def test_publishing_twice_posts_twice_like_a_real_platform(
        self, youtube: SandboxAdapter
    ) -> None:
        sent = request()

        first = youtube.publish(CREDENTIALS, sent)
        second = youtube.publish(CREDENTIALS, sent)

        assert first.post_id != second.post_id
        assert youtube.count(sent.reference) == 2

    def test_an_unknown_post_is_removed(self, youtube: SandboxAdapter) -> None:
        assert youtube.status(CREDENTIALS, "nope").status == RemoteStatus.REMOVED


class TestEditAndDelete:
    def test_edit_where_the_platform_allows_it(self, youtube: SandboxAdapter) -> None:
        post = youtube.publish(CREDENTIALS, request())

        youtube.edit(CREDENTIALS, post.post_id, title="New", caption="Newer")

    @pytest.mark.parametrize(
        ("platform", "title"),
        [(Platform.THREADS, None), (Platform.FACEBOOK, "New")],
    )
    def test_edit_is_rejected_elsewhere(
        self, platform: Platform, title: str | None
    ) -> None:
        adapter = SandboxAdapter(platform)
        post = adapter.publish(CREDENTIALS, request())

        with pytest.raises(PlatformError) as error:
            adapter.edit(CREDENTIALS, post.post_id, title=title, caption="New")

        assert error.value.reason == TargetFailureReason.REJECTED_BY_PLATFORM

    def test_delete_can_be_repeated(self, youtube: SandboxAdapter) -> None:
        sent = request()
        post = youtube.publish(CREDENTIALS, sent)

        youtube.delete(CREDENTIALS, post.post_id)
        youtube.delete(CREDENTIALS, post.post_id)

        removed = youtube.status(CREDENTIALS, post.post_id)
        assert removed.status == RemoteStatus.REMOVED
        assert youtube.exists(CREDENTIALS, sent.reference) is None

    @pytest.mark.parametrize("platform", [Platform.TIKTOK, Platform.INSTAGRAM])
    def test_assisted_platforms_cannot_delete(self, platform: Platform) -> None:
        adapter = SandboxAdapter(platform)
        post = adapter.publish(CREDENTIALS, request())

        with pytest.raises(PlatformError) as error:
            adapter.delete(CREDENTIALS, post.post_id)

        assert error.value.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_stats_are_the_same_each_time(youtube: SandboxAdapter) -> None:
    post = youtube.publish(CREDENTIALS, request())

    stats = youtube.stats(CREDENTIALS, post.post_id)

    assert stats == youtube.stats(CREDENTIALS, post.post_id)
    assert stats.views >= stats.likes >= stats.comments >= 0


class TestInjectedFailures:
    def test_only_the_named_platform_and_call_fail(
        self, youtube: SandboxAdapter, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv(
            FAILURES_VARIABLE, "youtube:publish:network, tiktok:stats:unknown"
        )
        sent = request()

        with pytest.raises(PlatformError) as error:
            youtube.publish(CREDENTIALS, sent)

        assert error.value.reason == TargetFailureReason.NETWORK
        assert youtube.exists(CREDENTIALS, sent.reference) is None
        SandboxAdapter(Platform.BLUESKY).publish(CREDENTIALS, sent)

    def test_a_lost_answer_leaves_the_post_published(
        self, youtube: SandboxAdapter, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:publish_answer:network")
        sent = request()

        with pytest.raises(PlatformError):
            youtube.publish(CREDENTIALS, sent)

        assert youtube.exists(CREDENTIALS, sent.reference) is not None

    @pytest.mark.parametrize("value", ["youtube:publish", "youtube:publish:nope"])
    def test_a_malformed_setting_is_an_error(
        self, value: str, youtube: SandboxAdapter, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, value)

        with pytest.raises(ValueError, match=FAILURES_VARIABLE):
            youtube.publish(CREDENTIALS, request())
