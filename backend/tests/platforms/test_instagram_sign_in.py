"""Signing in to Instagram through Meta's Unified login."""

import datetime as dt
from typing import Any

import pytest
import requests
from django.utils import timezone

from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.instagram import InstagramAdapter
from tests.platforms.fake_http import answer, query_of
from tests.platforms.fake_meta import (
    ACCOUNT,
    ACCOUNTS,
    GRANTED,
    PERMISSIONS,
    TOKEN,
    FakeMeta,
    refusal,
)

CALLBACK = "https://pushit.example/oauth/instagram/callback"
SIGNED_IN = Credentials("system-user-1", None, None)


@pytest.fixture(autouse=True)
def _keys(settings: Any) -> None:
    settings.META_APP_ID = "app"
    settings.META_APP_SECRET = "secret"
    settings.META_LOGIN_CONFIG_ID = "config"


@pytest.fixture
def meta() -> FakeMeta:
    return FakeMeta()


@pytest.fixture
def instagram(meta: FakeMeta) -> InstagramAdapter:
    return InstagramAdapter(http=meta)


def connect(instagram: InstagramAdapter) -> Any:
    return instagram.exchange_code(
        code="code", redirect_uri=CALLBACK, code_verifier="verifier"
    )


def failure_of(call: Any) -> PlatformError:
    with pytest.raises(PlatformError) as raised:
        call()
    assert "system-user" not in str(raised.value)
    assert "secret" not in str(raised.value)
    return raised.value


def test_the_creator_approves_on_meta_s_page(instagram: InstagramAdapter) -> None:
    url = instagram.authorization_url(
        state="state", redirect_uri=CALLBACK, code_challenge="challenge"
    )

    assert url.startswith("https://www.facebook.com/v27.0/dialog/oauth?")
    assert query_of(url) == {
        "client_id": "app",
        "config_id": "config",
        "redirect_uri": CALLBACK,
        "response_type": "code",
        "state": "state",
    }


def test_connects_the_account(instagram: InstagramAdapter, meta: FakeMeta) -> None:
    connection = connect(instagram)

    assert (connection.handle, connection.label, connection.account_type) == (
        "@lyes.makes",
        "Lyes makes",
        "creator",
    )
    assert connection.credentials == SIGNED_IN
    [asked] = meta.calls_to("POST", TOKEN)
    assert (asked["data"]["code"], asked["data"]["redirect_uri"]) == ("code", CALLBACK)


def test_an_account_with_no_name_goes_by_its_handle(
    instagram: InstagramAdapter, meta: FakeMeta
) -> None:
    meta.name = None

    assert connect(instagram).label == "lyes.makes"


def test_keeps_the_end_meta_gives(instagram: InstagramAdapter, meta: FakeMeta) -> None:
    """The login configuration says whether a sign-in ends."""
    meta.grant = {"expires_in": 5_184_000}

    ends = connect(instagram).credentials.expires_at

    assert abs(ends - timezone.now() - dt.timedelta(days=60)) < dt.timedelta(minutes=1)


@pytest.mark.parametrize("needed", ["instagram_basic", "instagram_content_publish"])
def test_refuses_a_sign_in_that_cannot_publish(
    instagram: InstagramAdapter, meta: FakeMeta, needed: str
) -> None:
    meta.granted = tuple(p for p in GRANTED if p != needed)

    error = failure_of(lambda: connect(instagram))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert needed in str(error)


@pytest.mark.parametrize(
    "accounts",
    [[], [{"id": ACCOUNT, "username": "one"}, {"id": "2", "username": "two"}]],
)
def test_refuses_none_or_several_accounts(
    instagram: InstagramAdapter, meta: FakeMeta, accounts: list
) -> None:
    """A post on the wrong account would be public."""
    meta.accounts = accounts

    error = failure_of(lambda: connect(instagram))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM


@pytest.mark.parametrize(
    ("url", "failure", "reason"),
    [
        (TOKEN, requests.ReadTimeout("no"), TargetFailureReason.NETWORK),
        (TOKEN, answer(503), TargetFailureReason.NETWORK),
        # A code used twice or too old.
        (TOKEN, refusal(400, 100, 36009), TargetFailureReason.REJECTED_BY_PLATFORM),
        (TOKEN, answer(200, {}), TargetFailureReason.UNKNOWN),
    ],
)
def test_why_a_sign_in_failed(
    instagram: InstagramAdapter,
    meta: FakeMeta,
    url: str,
    failure: Any,
    reason: TargetFailureReason,
) -> None:
    meta.fail("POST", url, failure)

    assert failure_of(lambda: connect(instagram)).reason == reason


def test_a_sign_in_is_kept_as_it_is(instagram: InstagramAdapter) -> None:
    """Meta gives no refresh token: one that ends is made again."""
    assert instagram.refresh(SIGNED_IN) == SIGNED_IN


def test_leaving_withdraws_pushit_s_access(
    instagram: InstagramAdapter, meta: FakeMeta
) -> None:
    instagram.revoke(SIGNED_IN)

    assert meta.revoked == ["system-user-1"]


def test_leaving_twice_is_fine(instagram: InstagramAdapter, meta: FakeMeta) -> None:
    instagram.revoke(SIGNED_IN)
    instagram.revoke(SIGNED_IN)

    assert meta.revoked == ["system-user-1"]


def test_an_outage_while_leaving_is_reported(
    instagram: InstagramAdapter, meta: FakeMeta
) -> None:
    meta.fail("DELETE", PERMISSIONS, answer(503))

    error = failure_of(lambda: instagram.revoke(SIGNED_IN))

    assert error.reason == TargetFailureReason.NETWORK


def test_reads_the_accounts_this_sign_in_is_for(
    instagram: InstagramAdapter, meta: FakeMeta
) -> None:
    connect(instagram)

    [asked] = meta.calls_to("GET", ACCOUNTS)
    assert asked["headers"] == {"Authorization": "Bearer system-user-1"}
