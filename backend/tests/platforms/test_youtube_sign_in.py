"""Connecting YouTube with Google's OAuth. Only HTTP is faked."""

import datetime as dt
import logging
from typing import Any

import pytest
import requests

from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.youtube import YoutubeAdapter
from tests.platforms.fake_google import (
    API,
    REVOKE,
    TOKEN,
    YOUTUBE_SCOPE,
    FakeGoogle,
    answer,
    query_of,
)

NOW = dt.datetime(2026, 11, 12, 15, 48, tzinfo=dt.UTC)
CALLBACK = "http://localhost:8000/oauth/youtube/callback"
SIGNED_IN = Credentials("old-access", "refresh-1", None)

pytestmark = pytest.mark.usefixtures("keys", "frozen")


@pytest.fixture
def keys(settings: Any) -> None:
    settings.YOUTUBE_CLIENT_ID = "client"
    settings.YOUTUBE_CLIENT_SECRET = "secret"


@pytest.fixture
def google() -> FakeGoogle:
    return FakeGoogle()


@pytest.fixture
def youtube(google: FakeGoogle) -> YoutubeAdapter:
    return YoutubeAdapter(http=google)


def exchange(youtube: YoutubeAdapter):
    return youtube.exchange_code(
        code="code", redirect_uri=CALLBACK, code_verifier="verifier"
    )


def test_the_creator_signs_in_on_google_s_own_page(youtube: YoutubeAdapter) -> None:
    url = youtube.authorization_url(
        state="state", redirect_uri=CALLBACK, code_challenge="challenge"
    )

    assert url.startswith("https://accounts.google.com/o/oauth2/v2/auth?")
    assert query_of(url) == {
        "client_id": "client",
        "redirect_uri": CALLBACK,
        "response_type": "code",
        "scope": YOUTUBE_SCOPE,
        "state": "state",
        "code_challenge": "challenge",
        "code_challenge_method": "S256",
        # A refresh token every time, the second sign-in included.
        "access_type": "offline",
        "prompt": "consent select_account",
    }


def test_the_code_gives_the_channel_and_its_tokens(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    connection = exchange(youtube)

    assert (connection.handle, connection.label, connection.account_type) == (
        "@lyes.makes",
        "Lyes makes",
        "channel",
    )
    assert connection.credentials == Credentials("access-1", "refresh-1", None)
    [asked] = google.calls_to("POST", TOKEN)
    assert asked["data"] == {
        "client_id": "client",
        "client_secret": "secret",
        "grant_type": "authorization_code",
        "code": "code",
        "redirect_uri": CALLBACK,
        "code_verifier": "verifier",
    }


def test_the_expiry_is_the_sign_in_s_not_the_access_token_s(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    """The access token ends within the hour; the account must not show it."""
    google.grant = {"refresh_token_expires_in": 604_800}

    assert exchange(youtube).credentials.expires_at == NOW + dt.timedelta(days=7)


def test_a_channel_without_a_handle_still_connects(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    google.channel = {"id": "UC1", "snippet": {"title": "Lyes makes"}}

    assert exchange(youtube).handle == ""


@pytest.mark.parametrize(
    "grant",
    [
        pytest.param({"scope": "openid"}, id="the YouTube box was unticked"),
        pytest.param({"refresh_token": None}, id="no lasting sign-in"),
    ],
)
def test_an_incomplete_grant_is_refused(
    youtube: YoutubeAdapter, google: FakeGoogle, grant: dict
) -> None:
    google.grant = grant

    with pytest.raises(PlatformError) as raised:
        exchange(youtube)

    assert raised.value.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_a_google_account_without_a_channel_is_refused(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    google.channel = None

    with pytest.raises(PlatformError) as raised:
        exchange(youtube)

    assert raised.value.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_refreshing_keeps_the_end_of_the_sign_in(youtube: YoutubeAdapter) -> None:
    """A new end at each refresh would remind the creator every hour."""
    ends = NOW + dt.timedelta(days=3)

    renewed = youtube.refresh(Credentials("old-access", "refresh-1", ends))

    assert renewed == Credentials("access-1", "refresh-1", ends)


@pytest.mark.parametrize(
    ("failure", "reason"),
    [
        (answer(400, {"error": "invalid_grant"}), TargetFailureReason.SIGN_IN_EXPIRED),
        # Our keys are wrong: no creator's sign-in may end for it.
        (answer(401, {"error": "invalid_client"}), TargetFailureReason.UNKNOWN),
        (answer(200, b"<html>"), TargetFailureReason.UNKNOWN),
        (answer(429), TargetFailureReason.NETWORK),
        (answer(503, b"<html>"), TargetFailureReason.NETWORK),
        (requests.ConnectTimeout("slow"), TargetFailureReason.NETWORK),
    ],
    ids=["ended", "our keys", "not JSON", "too many", "outage", "timeout"],
)
def test_why_a_refresh_failed(
    youtube: YoutubeAdapter,
    google: FakeGoogle,
    failure: Any,
    reason: TargetFailureReason,
) -> None:
    google.fail("POST", TOKEN, failure)

    with pytest.raises(PlatformError) as raised:
        youtube.refresh(SIGNED_IN)

    assert raised.value.reason == reason


def test_without_a_refresh_token_the_sign_in_has_ended(youtube: YoutubeAdapter) -> None:
    with pytest.raises(PlatformError) as raised:
        youtube.refresh(Credentials("old-access", None, None))

    assert raised.value.reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_revoking_ends_the_lasting_token(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    youtube.revoke(SIGNED_IN)

    assert google.revoked == ["refresh-1"]


def test_revoking_a_dead_token_is_harmless(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    google.fail("POST", REVOKE, answer(400, {"error": "invalid_token"}))

    youtube.revoke(SIGNED_IN)


def test_a_failed_revocation_is_a_platform_error(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    google.fail("POST", REVOKE, answer(503))

    with pytest.raises(PlatformError) as raised:
        youtube.revoke(SIGNED_IN)

    assert raised.value.reason == TargetFailureReason.NETWORK


def test_no_token_or_key_reaches_an_error_or_the_log(
    youtube: YoutubeAdapter, google: FakeGoogle, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.DEBUG)
    leaky = "POST /token?refresh_token=refresh-1&client_secret=secret failed"
    google.fail("POST", TOKEN, requests.ConnectionError(leaky))
    google.fail(
        "POST",
        TOKEN,
        answer(401, {"error": "invalid_client", "error_description": leaky}),
    )

    for _ in range(2):
        with pytest.raises(PlatformError) as raised:
            youtube.refresh(SIGNED_IN)
        assert "refresh-1" not in str(raised.value)
    assert "refresh-1" not in caplog.text


def test_the_channel_is_asked_for_with_the_new_token(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    exchange(youtube)

    [asked] = google.calls_to("GET", f"{API}/channels")
    assert asked["headers"]["Authorization"] == "Bearer access-1"
    assert asked["params"] == {"part": "snippet", "mine": "true"}
