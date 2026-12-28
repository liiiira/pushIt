"""docs/API.md §4.2: what a TikTok account may post now, for D7."""

import dataclasses
import datetime as dt

import pytest
from rest_framework.test import APIClient

from pushit.accounts.models import ConnectedAccount
from pushit.core.choices import AccountMode, Platform
from pushit.platforms.sandbox import FAILURES_VARIABLE, SandboxAdapter
from tests.contract import assert_shape
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db


def account(user, platform=Platform.TIKTOK, **fields) -> ConnectedAccount:
    defaults = {
        "mode": AccountMode.AUTOMATIC,
        "handle": "@lyes.makes",
        "label": "Lyes makes",
        "account_type": "creator",
        "access_token": "act.access",
        "refresh_token": "rft.refresh",
        "sign_in_expires_at": dt.datetime.now(dt.UTC) + dt.timedelta(days=90),
    }
    return ConnectedAccount.objects.create(
        user=user, platform=platform, **defaults | fields
    )


def options_of(client: APIClient, target: ConnectedAccount):
    return client.get(f"/api/v1/accounts/{target.id}/tiktok")


def test_gives_what_the_account_may_post(client: APIClient, user) -> None:
    response = options_of(client, account(user))

    assert response.status_code == 200
    assert_shape(response.json(), "accounts_tiktok.json")
    assert response.json()["privacy_options"] == [
        "everyone",
        "friends",
        "followers",
        "onlyMe",
    ], "the sandbox offers every choice"


def test_no_longest_video_is_null_not_zero(
    client: APIClient, user, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The app would take 0 as "every video is too long"."""
    read = SandboxAdapter.creator
    monkeypatch.setattr(
        SandboxAdapter,
        "creator",
        lambda *args: dataclasses.replace(read(*args), max_duration=None),
    )

    response = options_of(client, account(user))

    assert response.json()["max_duration_ms"] is None


def test_another_user_s_account_is_not_found(client: APIClient) -> None:
    response = options_of(client, account(UserFactory()))

    assert response.status_code == 404


def test_only_a_tiktok_account_has_them(client: APIClient, user) -> None:
    response = options_of(client, account(user, platform=Platform.YOUTUBE))

    assert response.status_code == 400
    assert response.json()["error"]["fields"] == {"id": ["not_tiktok"]}


def test_an_assisted_account_has_no_sign_in_to_ask_with(
    client: APIClient, user
) -> None:
    assisted = account(user, mode=AccountMode.ASSISTED, access_token=None)

    response = options_of(client, assisted)

    assert response.status_code == 400
    assert response.json()["error"]["fields"] == {"account": ["no_sign_in"]}


@pytest.mark.parametrize("reason", ["signInExpired", "network", "rejectedByPlatform"])
def test_tiktok_s_refusal_names_its_reason(
    client: APIClient, user, monkeypatch: pytest.MonkeyPatch, reason: str
) -> None:
    monkeypatch.setenv(FAILURES_VARIABLE, f"tiktok:creator:{reason}")

    response = options_of(client, account(user))

    assert response.status_code == 400
    assert response.json()["error"]["fields"] == {"account": [reason]}
