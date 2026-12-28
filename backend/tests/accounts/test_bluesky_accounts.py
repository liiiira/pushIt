"""Connecting Bluesky itself: the creator types their handle and an app
password on pushIt's page, then the app finishes as for any platform."""

import sys
from typing import Any

import pytest
from django.core.signals import got_request_exception
from django.http import HttpRequest
from django.test import Client
from django.views.debug import ExceptionReporter
from rest_framework.test import APIClient

from pushit.accounts.models import ConnectedAccount
from pushit.core.choices import AccountMode, Platform
from pushit.platforms import registry
from pushit.platforms.bluesky import BlueskyAdapter
from pushit.users.models import User
from tests.clients import signed_in
from tests.platforms.fake_bluesky import (
    ACCOUNT_PASSWORD,
    APP_PASSWORD,
    HANDLE,
    PDS,
    FakeBluesky,
)
from tests.platforms.fake_http import answer, query_of
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db

CALLBACK = "http://localhost:8000/oauth/bluesky/callback"


@pytest.fixture
def bluesky(settings: Any, monkeypatch: pytest.MonkeyPatch) -> FakeBluesky:
    settings.BLUESKY_ENABLED = True
    fake = FakeBluesky()
    monkeypatch.setitem(registry._REAL, Platform.BLUESKY, BlueskyAdapter(http=fake))
    return fake


@pytest.fixture
def page(client: APIClient, bluesky: FakeBluesky) -> str:
    """pushIt's sign-in page, as the app opens it in the browser."""
    started = client.post(
        "/api/v1/accounts/connect",
        {"platform": "bluesky", "mode": "automatic"},
        format="json",
    )
    assert started.status_code == 200, started.json()
    return started.json()["authorization_url"]


def type_in(page: str, **typed: str) -> Any:
    """The browser has no API token."""
    state = query_of(page)["state"]
    fields = {"state": state, "identifier": HANDLE, "password": APP_PASSWORD}
    return Client().post(page.split("?", maxsplit=1)[0], fields | typed)


def finish(client: APIClient, back: str) -> Any:
    result = query_of(back)["result"]
    return client.post(
        "/api/v1/accounts/oauth/complete", {"result": result}, format="json"
    )


def test_the_app_opens_pushit_s_sign_in_page(page: str) -> None:
    assert page.startswith("http://localhost:8000/oauth/bluesky/sign-in?state=")


def test_the_page_asks_for_the_handle_and_an_app_password(page: str) -> None:
    shown = Client().get(page)

    assert shown.status_code == 200
    html = shown.content.decode()
    assert 'name="identifier"' in html
    assert 'type="password"' in html
    assert "App passwords" in html
    assert "no-store" in shown["Cache-Control"]


def test_connects_the_account(
    client: APIClient, user: User, page: str, bluesky: FakeBluesky
) -> None:
    typed = type_in(page)
    assert typed.status_code == 302
    assert typed["Location"].startswith(f"{CALLBACK}?")

    back = Client().get(typed["Location"])
    connected = finish(client, back["Location"])

    assert connected.status_code == 200, connected.json()
    assert (connected.json()["handle"], connected.json()["label"]) == (
        f"@{HANDLE}",
        "Lyes makes",
    )
    account = ConnectedAccount.objects.get(user=user)
    assert account.mode == AccountMode.AUTOMATIC
    assert account.refresh_token in bluesky.refresh
    assert account.access_expires_at < account.sign_in_expires_at
    assert APP_PASSWORD not in str(ConnectedAccount.objects.values().get())


def test_a_wrong_password_shows_the_page_again(page: str) -> None:
    typed = type_in(page, password="nope")

    assert typed.status_code == 400
    assert "refused" in typed.content.decode()
    assert APP_PASSWORD not in typed.content.decode()
    # The attempt is still there: the creator types it again.
    assert type_in(page).status_code == 302


def test_the_account_s_own_password_is_refused(page: str) -> None:
    typed = type_in(page, password=ACCOUNT_PASSWORD)

    assert typed.status_code == 400
    assert "app password" in typed.content.decode()


def test_an_outage_says_to_try_again(page: str, bluesky: FakeBluesky) -> None:
    bluesky.fail("POST", f"{PDS}/com.atproto.server.createSession", answer(502))

    typed = type_in(page)

    assert typed.status_code == 400
    assert "try again" in typed.content.decode().lower()


def test_an_error_report_never_tells_the_password(
    page: str, bluesky: FakeBluesky
) -> None:
    """Django's error email lists the form's fields and, as HTML, what each
    function held. Here Bluesky's answer lacks the tokens."""
    bluesky.fail("POST", f"{PDS}/com.atproto.server.createSession", answer(200, {}))
    reports: list[str] = []

    def report(request: HttpRequest, **_: Any) -> None:
        reporter = ExceptionReporter(request, *sys.exc_info())
        reports.extend([reporter.get_traceback_text(), reporter.get_traceback_html()])

    got_request_exception.connect(report)
    try:
        with pytest.raises(KeyError):
            type_in(page)
    finally:
        got_request_exception.disconnect(report)

    text, html = reports
    assert HANDLE in text
    assert APP_PASSWORD not in text
    assert "sign_in" in html
    assert APP_PASSWORD not in html


def test_an_unknown_attempt_is_an_invalid_link(bluesky: FakeBluesky) -> None:
    assert Client().get("/oauth/bluesky/sign-in?state=nope").status_code == 400
    assert Client().post("/oauth/bluesky/sign-in", {"state": "nope"}).status_code == 400


def test_the_page_of_another_platform_is_an_invalid_link(
    client: APIClient, bluesky: FakeBluesky
) -> None:
    started = client.post(
        "/api/v1/accounts/connect",
        {"platform": "youtube", "mode": "automatic"},
        format="json",
    ).json()
    state = query_of(started["authorization_url"])["state"]

    assert Client().get(f"/oauth/youtube/sign-in?state={state}").status_code == 400
    assert Client().get(f"/oauth/bluesky/sign-in?state={state}").status_code == 400


def test_bluesky_on_the_sandbox_has_no_sign_in_page(client: APIClient) -> None:
    started = client.post(
        "/api/v1/accounts/connect",
        {"platform": "bluesky", "mode": "automatic"},
        format="json",
    ).json()
    state = query_of(started["authorization_url"])["state"]

    assert started["authorization_url"].startswith(
        "http://localhost:8000/oauth/sandbox/consent?"
    )
    assert Client().get(f"/oauth/bluesky/sign-in?state={state}").status_code == 400


def test_the_signed_in_app_must_be_the_one_that_started(
    page: str, bluesky: FakeBluesky
) -> None:
    back = Client().get(type_in(page)["Location"])

    refused = finish(signed_in(UserFactory()), back["Location"])

    assert refused.status_code == 400
    assert not ConnectedAccount.objects.exists()
