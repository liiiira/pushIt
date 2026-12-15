"""Connecting, reconnecting and leaving YouTube itself: the accounts API with
the real adapter, on a fake Google."""

from typing import Any

import pytest
from rest_framework.test import APIClient

from pushit.accounts.models import ConnectedAccount
from pushit.core.choices import AccountMode, Platform
from pushit.platforms import registry
from pushit.platforms.youtube import YoutubeAdapter
from pushit.users.models import User
from tests.platforms.fake_google import FakeGoogle, query_of

pytestmark = pytest.mark.django_db


@pytest.fixture
def google(settings: Any, monkeypatch: pytest.MonkeyPatch) -> FakeGoogle:
    settings.YOUTUBE_CLIENT_ID = "client"
    settings.YOUTUBE_CLIENT_SECRET = "secret"
    fake = FakeGoogle()
    monkeypatch.setitem(registry._REAL, Platform.YOUTUBE, YoutubeAdapter(http=fake))
    return fake


@pytest.fixture
def account(user: User) -> ConnectedAccount:
    return ConnectedAccount.objects.create(
        user=user,
        platform=Platform.YOUTUBE,
        mode=AccountMode.AUTOMATIC,
        account_type="channel",
        access_token="access-0",
        refresh_token="refresh-0",
    )


def sign_in(client: APIClient, authorization_url: str) -> dict:
    """The creator approves on Google's page and comes back to the app."""
    state = query_of(authorization_url)["state"]
    back = client.get(f"/oauth/youtube/callback?code=code&state={state}")
    result = query_of(back["Location"])["result"]
    finished = client.post(
        "/api/v1/accounts/oauth/complete", {"result": result}, format="json"
    )
    assert finished.status_code == 200, finished.json()
    return finished.json()


def test_connects_the_creator_s_channel(client, user, google: FakeGoogle) -> None:
    started = client.post(
        "/api/v1/accounts/connect",
        {"platform": "youtube", "mode": "automatic"},
        format="json",
    ).json()

    connected = sign_in(client, started["authorization_url"])

    assert started["authorization_url"].startswith("https://accounts.google.com/")
    assert (connected["label"], connected["handle"], connected["health"]) == (
        "Lyes makes",
        "@lyes.makes",
        "connected",
    )
    account = ConnectedAccount.objects.get(user=user)
    assert (account.account_type, account.refresh_token) == ("channel", "refresh-1")


def test_reconnecting_leaves_the_new_sign_in_alive(
    client, account, google: FakeGoogle, django_capture_on_commit_callbacks
) -> None:
    """Google ends every token of the account when one is revoked, the one
    just granted included."""
    started = client.post(f"/api/v1/accounts/{account.pk}/reconnect").json()

    with django_capture_on_commit_callbacks(execute=True):
        sign_in(client, started["authorization_url"])

    account.refresh_from_db()
    assert account.refresh_token == "refresh-1"
    assert google.revoked == []


def test_disconnecting_ends_pushit_s_access(
    client, account, google: FakeGoogle, django_capture_on_commit_callbacks
) -> None:
    with django_capture_on_commit_callbacks(execute=True):
        client.delete(f"/api/v1/accounts/{account.pk}")

    assert google.revoked == ["refresh-0"]


def test_going_assisted_ends_pushit_s_access(
    client, account, google: FakeGoogle, django_capture_on_commit_callbacks
) -> None:
    with django_capture_on_commit_callbacks(execute=True):
        client.post(
            "/api/v1/accounts/connect",
            {"platform": "youtube", "mode": "assisted"},
            format="json",
        )

    assert google.revoked == ["refresh-0"]
