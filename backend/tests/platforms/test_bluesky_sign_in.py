"""Signing in to Bluesky with an app password, and keeping the sign-in alive."""

import datetime as dt
from typing import Any

import pytest
import requests

from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.bluesky import BlueskyAdapter
from pushit.platforms.choices import TargetFailureReason
from tests.platforms.fake_bluesky import (
    ACCOUNT_PASSWORD,
    APP_PASSWORD,
    APPVIEW,
    HANDLE,
    ISSUED_AT,
    PDS,
    REFRESH_LASTS,
    FakeBluesky,
    token,
)
from tests.platforms.fake_http import answer

NOW = dt.datetime.fromtimestamp(ISSUED_AT, dt.UTC)
CALLBACK = "https://pushit.example/oauth/bluesky/callback"

pytestmark = pytest.mark.usefixtures("frozen")


@pytest.fixture
def bluesky() -> FakeBluesky:
    return FakeBluesky()


@pytest.fixture
def adapter(bluesky: FakeBluesky) -> BlueskyAdapter:
    return BlueskyAdapter(http=bluesky)


def connect(adapter: BlueskyAdapter, **typed: str) -> Any:
    code = adapter.sign_in(
        identifier=typed.get("identifier", HANDLE),
        password=typed.get("password", APP_PASSWORD),
    )
    return adapter.exchange_code(code=code, redirect_uri=CALLBACK, code_verifier="")


def signed_in(bluesky: FakeBluesky, **tokens: str) -> Credentials:
    made = bluesky.sign_in_tokens() | tokens
    return Credentials(
        made["accessJwt"],
        made["refreshJwt"],
        NOW + dt.timedelta(seconds=REFRESH_LASTS),
    )


def failure_of(call: Any) -> PlatformError:
    with pytest.raises(PlatformError) as raised:
        call()
    assert APP_PASSWORD not in str(raised.value)
    assert "eyJ" not in str(raised.value), "no token in the message"
    return raised.value


def test_the_creator_types_the_app_password_on_pushit_s_page(
    adapter: BlueskyAdapter,
) -> None:
    url = adapter.authorization_url(
        state="state", redirect_uri=CALLBACK, code_challenge="challenge"
    )

    assert url == "https://pushit.example/oauth/bluesky/sign-in?state=state"


def test_connects_the_account(adapter: BlueskyAdapter, bluesky: FakeBluesky) -> None:
    connection = connect(adapter)

    assert (connection.handle, connection.label, connection.account_type) == (
        f"@{HANDLE}",
        "Lyes makes",
        "creator",
    )
    credentials = connection.credentials
    assert credentials.access_token in bluesky.access
    assert credentials.refresh_token in bluesky.refresh
    # The sign-in lasts as long as its refresh token.
    assert credentials.expires_at == NOW + dt.timedelta(seconds=REFRESH_LASTS)


@pytest.mark.parametrize(
    "typed", [f"@{HANDLE}", f"  {HANDLE.upper()} ", f"@{HANDLE}\n"]
)
def test_the_handle_is_read_as_bluesky_writes_it(
    adapter: BlueskyAdapter, typed: str
) -> None:
    assert connect(adapter, identifier=typed).handle == f"@{HANDLE}"


def test_without_a_display_name_the_label_is_the_handle(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    bluesky.display_name = ""

    assert connect(adapter).label == HANDLE


def test_a_code_works_once(adapter: BlueskyAdapter) -> None:
    code = adapter.sign_in(identifier=HANDLE, password=APP_PASSWORD)
    adapter.exchange_code(code=code, redirect_uri=CALLBACK, code_verifier="")

    error = failure_of(
        lambda: adapter.exchange_code(
            code=code, redirect_uri=CALLBACK, code_verifier=""
        )
    )

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_an_unknown_handle_is_refused(adapter: BlueskyAdapter) -> None:
    error = failure_of(
        lambda: adapter.sign_in(identifier="nobody.bsky.social", password=APP_PASSWORD)
    )

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_a_wrong_password_is_refused(adapter: BlueskyAdapter) -> None:
    error = failure_of(lambda: adapter.sign_in(identifier=HANDLE, password="nope"))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_the_account_s_own_password_is_refused_and_its_session_ended(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    """It would let pushIt change the account itself: only an app password."""
    error = failure_of(
        lambda: adapter.sign_in(identifier=HANDLE, password=ACCOUNT_PASSWORD)
    )

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert "app password" in str(error)
    assert bluesky.refresh == set(), "the session is deleted"


def test_a_privileged_app_password_is_fine(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    bluesky.app_password_scope = "com.atproto.appPassPrivileged"

    assert connect(adapter).handle == f"@{HANDLE}"


def test_an_outage_is_a_network_error(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    bluesky.fail("POST", f"{PDS}/com.atproto.server.createSession", answer(502))

    error = failure_of(
        lambda: adapter.sign_in(identifier=HANDLE, password=APP_PASSWORD)
    )

    assert error.reason == TargetFailureReason.NETWORK


def test_no_answer_is_a_network_error(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    bluesky.fail(
        "GET",
        f"{APPVIEW}/com.atproto.identity.resolveHandle",
        requests.ConnectTimeout("no answer"),
    )

    error = failure_of(
        lambda: adapter.sign_in(identifier=HANDLE, password=APP_PASSWORD)
    )

    assert error.reason == TargetFailureReason.NETWORK


def test_the_handle_is_resolved_on_the_public_appview(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    connect(adapter)

    (call,) = bluesky.calls_to("GET", f"{APPVIEW}/com.atproto.identity.resolveHandle")
    assert call["params"] == {"handle": HANDLE}


def test_refresh_gives_new_tokens_and_a_new_end(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    old = signed_in(bluesky)
    later = ISSUED_AT + 3600
    bluesky.now = later

    renewed = adapter.refresh(old)

    assert renewed.access_token in bluesky.access
    assert renewed.refresh_token in bluesky.refresh
    assert old.refresh_token not in bluesky.refresh, "Bluesky takes each one once"
    assert renewed.expires_at == dt.datetime.fromtimestamp(
        later + REFRESH_LASTS, dt.UTC
    )


def test_a_refresh_token_that_ended_ends_the_sign_in(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    old = signed_in(bluesky)
    adapter.refresh(old)

    error = failure_of(lambda: adapter.refresh(old))

    assert error.reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_revoke_ends_the_session(adapter: BlueskyAdapter, bluesky: FakeBluesky) -> None:
    credentials = signed_in(bluesky)

    adapter.revoke(credentials)

    assert credentials.refresh_token not in bluesky.refresh


def test_revoking_an_ended_session_is_fine(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    credentials = signed_in(bluesky)
    adapter.revoke(credentials)

    adapter.revoke(credentials)


def test_revoking_ends_this_sign_in_only(adapter: BlueskyAdapter) -> None:
    """The app password goes on, and so does a newer sign-in made with it."""
    assert adapter.revoking_ends_every_sign_in is False


@pytest.mark.parametrize(
    ("left", "ends_soon"),
    [
        (dt.timedelta(hours=2), False),
        (dt.timedelta(minutes=16), False),
        (dt.timedelta(minutes=14), True),
        (dt.timedelta(minutes=-5), True),
    ],
)
def test_the_access_token_is_renewed_before_it_ends(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, left: dt.timedelta, ends_soon: bool
) -> None:
    """It lasts 2 hours; the sign-in, 90 days. A call takes minutes at most."""
    access = token("com.atproto.appPass", exp=ISSUED_AT + int(left.total_seconds()))

    assert adapter.access_ends_soon(signed_in(bluesky, accessJwt=access)) is ends_soon


def test_an_unreadable_access_token_is_renewed(
    adapter: BlueskyAdapter, bluesky: FakeBluesky
) -> None:
    assert adapter.access_ends_soon(signed_in(bluesky, accessJwt="not-a-jwt"))
