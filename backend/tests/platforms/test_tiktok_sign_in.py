"""Signing in to TikTok with Login Kit, and what the creator may post."""

import datetime as dt
from typing import Any

import pytest
import requests

from pushit.platforms.adapter import Credentials, PlatformError, TikTokCreator
from pushit.platforms.choices import TargetFailureReason, TikTokPrivacy
from pushit.platforms.tiktok import TikTokAdapter
from tests.platforms.fake_http import answer, query_of
from tests.platforms.fake_tiktok import (
    ACCESS_LASTS,
    CLIENT_KEY,
    CLIENT_SECRET,
    CREATOR,
    FORWARDER,
    NICKNAME,
    REFRESH_LASTS,
    REVOKE,
    TOKEN,
    USERNAME,
    FakeTikTok,
    oauth_error,
)

NOW = dt.datetime(2026, 12, 22, 12, tzinfo=dt.UTC)
CALLBACK = "https://pushit.example/oauth/tiktok/callback"

pytestmark = pytest.mark.usefixtures("frozen")


@pytest.fixture(autouse=True)
def _keys(settings: Any) -> None:
    settings.TIKTOK_CLIENT_KEY = CLIENT_KEY
    settings.TIKTOK_CLIENT_SECRET = CLIENT_SECRET
    settings.TIKTOK_REDIRECT_URI = FORWARDER
    # As if TikTok had audited pushIt: every privacy the account offers.
    settings.TIKTOK_AUDITED = True


@pytest.fixture
def tiktok() -> FakeTikTok:
    return FakeTikTok()


@pytest.fixture
def adapter(tiktok: FakeTikTok) -> TikTokAdapter:
    return TikTokAdapter(http=tiktok)


def signed_in(tiktok: FakeTikTok) -> Credentials:
    made = tiktok.tokens()
    return Credentials(made["access_token"], made["refresh_token"], None)


def connect(adapter: TikTokAdapter, code: str = "the-code") -> Any:
    return adapter.exchange_code(code=code, redirect_uri=CALLBACK, code_verifier="v")


def failure_of(call: Any) -> PlatformError:
    with pytest.raises(PlatformError) as raised:
        call()
    assert CLIENT_SECRET not in str(raised.value)
    assert "act." not in str(raised.value)
    assert "rft." not in str(raised.value)
    return raised.value


def test_the_creator_approves_on_tiktok_s_page(adapter: TikTokAdapter) -> None:
    """TikTok only sends the creator back to a registered https page: the
    forwarding page, which passes the answer on to this server's callback."""
    url = adapter.authorization_url(
        state="state", redirect_uri=CALLBACK, code_challenge="challenge"
    )

    assert url.startswith("https://www.tiktok.com/v2/auth/authorize/?")
    assert query_of(url) == {
        "client_key": CLIENT_KEY,
        "scope": "user.info.basic,video.publish",
        "response_type": "code",
        "redirect_uri": FORWARDER,
        "state": "state",
    }


def test_connects_the_account(adapter: TikTokAdapter, tiktok: FakeTikTok) -> None:
    connection = connect(adapter)

    assert (connection.handle, connection.label, connection.account_type) == (
        f"@{USERNAME}",
        NICKNAME,
        "creator",
    )
    credentials = connection.credentials
    assert credentials.access_token in tiktok.access
    assert credentials.refresh_token in tiktok.refresh
    assert credentials.expires_at == NOW + dt.timedelta(seconds=REFRESH_LASTS)
    # Renewed before a call that might outlast it.
    assert credentials.access_expires_at == NOW + dt.timedelta(seconds=ACCESS_LASTS)


def test_a_used_code_is_refused(adapter: TikTokAdapter) -> None:
    connect(adapter)

    error = failure_of(lambda: connect(adapter))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_an_answer_that_holds_an_error_is_refused_whatever_its_status(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    refused = oauth_error(400, "invalid_grant", "Authorization code is expired.")
    refused.status_code = 200
    tiktok.fail("POST", TOKEN, refused)

    error = failure_of(lambda: connect(adapter))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_posting_must_be_approved(adapter: TikTokAdapter, tiktok: FakeTikTok) -> None:
    """The creator can untick a permission on TikTok's page."""
    tiktok.granted = "user.info.basic"

    error = failure_of(lambda: connect(adapter))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert "post" in str(error)
    assert tiktok.access == set(), "the tokens of a refused sign-in are revoked"


def test_an_outage_is_a_network_error(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    tiktok.fail("POST", TOKEN, answer(503, b"busy"))

    assert failure_of(lambda: connect(adapter)).reason == TargetFailureReason.NETWORK


def test_no_answer_is_a_network_error(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    tiktok.fail("POST", TOKEN, requests.ConnectTimeout("no answer"))

    assert failure_of(lambda: connect(adapter)).reason == TargetFailureReason.NETWORK


def test_refresh_gives_new_tokens_and_new_ends(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    old = signed_in(tiktok)

    renewed = adapter.refresh(old)

    assert renewed.access_token in tiktok.access
    assert renewed.refresh_token in tiktok.refresh
    assert old.refresh_token not in tiktok.refresh
    assert renewed.expires_at == NOW + dt.timedelta(seconds=REFRESH_LASTS)
    assert renewed.access_expires_at == NOW + dt.timedelta(seconds=ACCESS_LASTS)


def test_a_refresh_token_tiktok_no_longer_takes_is_signed_out(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    old = signed_in(tiktok)
    adapter.refresh(old)

    error = failure_of(lambda: adapter.refresh(old))

    assert error.reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_revoking_ends_the_creator_s_approval(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    adapter.revoke(signed_in(tiktok))

    assert tiktok.access == tiktok.refresh == set()
    assert tiktok.calls_to("POST", REVOKE)[0]["data"]["client_secret"] == CLIENT_SECRET


def test_revoking_a_token_already_ended_is_fine(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    credentials = signed_in(tiktok)
    adapter.revoke(credentials)

    adapter.revoke(credentials)


def test_revoking_during_an_outage_fails(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    tiktok.fail("POST", REVOKE, answer(500, b""))

    error = failure_of(lambda: adapter.revoke(signed_in(tiktok)))

    assert error.reason == TargetFailureReason.NETWORK


def test_revoking_ends_every_sign_in(adapter: TikTokAdapter) -> None:
    assert adapter.revoking_ends_every_sign_in is True


def test_reads_what_the_creator_may_post(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    tiktok.privacy_options = ["FOLLOWER_OF_CREATOR", "SELF_ONLY", "SOMETHING_NEW"]
    tiktok.comment_disabled = True
    tiktok.max_duration_s = 300

    creator = adapter.creator(signed_in(tiktok))

    assert creator == TikTokCreator(
        username=USERNAME,
        nickname=NICKNAME,
        privacy_options=(TikTokPrivacy.FOLLOWERS, TikTokPrivacy.ONLY_ME),
        comments_off=True,
        duet_off=False,
        stitch_off=True,
        max_duration=dt.timedelta(minutes=5),
    )


def test_no_longest_video_from_tiktok_is_no_limit(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    tiktok.max_duration_s = None

    assert adapter.creator(signed_in(tiktok)).max_duration is None


def test_an_account_without_a_nickname_goes_by_its_username(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    tiktok.nickname = ""

    assert adapter.creator(signed_in(tiktok)).nickname == USERNAME


def test_until_tiktok_audits_pushit_only_me_is_offered(
    adapter: TikTokAdapter, tiktok: FakeTikTok, settings: Any
) -> None:
    settings.TIKTOK_AUDITED = False

    creator = adapter.creator(signed_in(tiktok))

    assert creator.privacy_options == (TikTokPrivacy.ONLY_ME,)


def test_a_creator_who_may_not_post_now_is_refused(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    """TikTok answers 200 with the code in the body."""
    tiktok.cannot_post = "spam_risk_too_many_posts"

    error = failure_of(lambda: adapter.creator(signed_in(tiktok)))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert "too many" in str(error)


def test_an_access_token_tiktok_no_longer_takes_is_signed_out(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    ended = Credentials("act.ended", "rft.ended", None)

    error = failure_of(lambda: adapter.creator(ended))

    assert error.reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_too_many_calls_is_a_network_error(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    body = {"data": {}, "error": {"code": "rate_limit_exceeded", "message": ""}}
    tiktok.fail("POST", CREATOR, answer(429, body))

    error = failure_of(lambda: adapter.creator(signed_in(tiktok)))

    assert error.reason == TargetFailureReason.NETWORK
