"""Sign-in and the other doors to an account are rate limited, so a password
cannot be guessed without limit."""

import datetime as dt

import pytest
import time_machine
from rest_framework.test import APIClient

from tests.production import production_settings
from tests.users.factories import UserFactory
from tests.users.test_auth_api import PASSWORD

AUTH_PATHS = ["auth/token", "auth/register", "auth/google", "auth/password-reset"]
T0 = dt.datetime(2026, 12, 13, 18, tzinfo=dt.UTC)


def post(client: APIClient, path: str, body: dict | None = None, address: str = ""):
    return client.post(
        f"/api/v1/{path}",
        body or {},
        format="json",
        REMOTE_ADDR=address or "203.0.113.7",
    )


def sign_in(client: APIClient, email: str, password: str = PASSWORD):
    return post(client, "auth/token", {"email": email, "password": password})


@pytest.mark.django_db
@pytest.mark.parametrize("path", AUTH_PATHS)
def test_an_address_gets_twenty_tries_a_minute(api_client: APIClient, path) -> None:
    with time_machine.travel(T0, tick=False):
        tries = [post(api_client, path).status_code for _ in range(20)]
        refused = post(api_client, path)
        elsewhere = post(api_client, path, address="198.51.100.9")

    assert 429 not in tries
    assert refused.status_code == 429
    assert refused.json()["error"]["code"] == "throttled"
    assert elsewhere.status_code != 429


@pytest.mark.django_db
def test_the_four_doors_share_the_count(api_client: APIClient) -> None:
    with time_machine.travel(T0, tick=False):
        for path in AUTH_PATHS * 5:
            post(api_client, path)
        refused = post(api_client, "auth/token")

    assert refused.status_code == 429


@pytest.mark.django_db
def test_the_count_starts_again_a_minute_later(api_client: APIClient) -> None:
    with time_machine.travel(T0, tick=False):
        for _ in range(21):
            post(api_client, "auth/token")
    with time_machine.travel(T0 + dt.timedelta(minutes=1, seconds=1), tick=False):
        again = post(api_client, "auth/token")

    assert again.status_code == 400


@pytest.mark.django_db
def test_ten_wrong_passwords_lock_the_email_for_fifteen_minutes(
    api_client: APIClient,
) -> None:
    UserFactory(email="lyes@example.com")
    UserFactory(email="sam@example.com")

    with time_machine.travel(T0, tick=False):
        wrong = [
            sign_in(api_client, "lyes@example.com", "wrong").status_code
            for _ in range(10)
        ]
        # Even the right password, in any case: the guesser may find it next.
        locked = sign_in(api_client, "LYES@example.com")
        other = sign_in(api_client, "sam@example.com")
    with time_machine.travel(T0 + dt.timedelta(minutes=15, seconds=1), tick=False):
        later = sign_in(api_client, "lyes@example.com")

    assert wrong == [400] * 10
    assert locked.status_code == 429
    assert locked.json()["error"]["code"] == "throttled"
    assert other.status_code == 200
    assert later.status_code == 200


@pytest.mark.django_db
def test_signing_in_clears_the_wrong_passwords(api_client: APIClient) -> None:
    UserFactory(email="lyes@example.com")

    with time_machine.travel(T0, tick=False):
        for _ in range(5):
            sign_in(api_client, "lyes@example.com", "wrong")
        first = sign_in(api_client, "lyes@example.com")
        for _ in range(9):
            sign_in(api_client, "lyes@example.com", "wrong")
        second = sign_in(api_client, "lyes@example.com")

    assert (first.status_code, second.status_code) == (200, 200)


def test_production_counts_the_address_caddy_forwards() -> None:
    """The API is reached only through Caddy (compose.prod.yaml), which sets
    X-Forwarded-For to the client: without this, every client would share
    Caddy's address, and one count."""
    framework = production_settings("REST_FRAMEWORK")["REST_FRAMEWORK"]

    assert framework["NUM_PROXIES"] == 1
