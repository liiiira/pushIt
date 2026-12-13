from typing import Any

import pytest
from google.oauth2 import id_token
from rest_framework.test import APIClient

from pushit.users.models import User
from tests.contract import assert_shape
from tests.users.factories import UserFactory

CLIENT_IDS = ["web-client.apps.googleusercontent.com"]
GOOD_TOKEN = "google-id-token"


@pytest.fixture(autouse=True)
def google(monkeypatch: pytest.MonkeyPatch, settings: Any) -> dict:
    """Google answers for GOOD_TOKEN with these claims, for our client ids only."""
    settings.GOOGLE_CLIENT_IDS = CLIENT_IDS
    claims = {
        "sub": "1234567890",
        "email": "lyes@example.com",
        "email_verified": True,
        "name": "Lyes B.",
    }

    def verify(token: str, request: object, audience: list[str]) -> dict:
        if token != GOOD_TOKEN or audience != CLIENT_IDS:
            message = "Wrong token or audience"
            raise ValueError(message)
        return claims

    monkeypatch.setattr(id_token, "verify_oauth2_token", verify)
    return claims


def check_misses_once(monkeypatch: pytest.MonkeyPatch) -> None:
    """The first lookup of the email misses: the other request commits just after."""
    lookup = User.objects.filter
    calls: list[None] = []

    def missing_first(*args, **kwargs):
        calls.append(None)
        return User.objects.none() if len(calls) == 1 else lookup(*args, **kwargs)

    monkeypatch.setattr(User.objects, "filter", missing_first)


def continue_with_google(client: APIClient, token: str = GOOD_TOKEN, **extra: str):
    body = {"id_token": token, "time_zone": "Africa/Algiers"} | extra
    return client.post("/api/v1/auth/google", body, format="json")


@pytest.mark.django_db
def test_a_new_creator_gets_a_verified_account(api_client: APIClient) -> None:
    response = continue_with_google(api_client)

    assert response.status_code == 200
    assert_shape(response.json(), "auth_tokens.json")
    user = User.objects.get()
    assert (user.email, user.name, user.time_zone) == (
        "lyes@example.com",
        "Lyes B.",
        "Africa/Algiers",
    )
    assert user.is_email_verified
    assert not user.has_usable_password()


@pytest.mark.django_db
def test_two_sign_ins_at_once_share_one_new_account(
    api_client: APIClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    """A double tap: both find no account; the later signs in to the other's."""
    user = UserFactory(email="lyes@example.com", is_email_verified=True)
    check_misses_once(monkeypatch)

    response = continue_with_google(api_client)

    assert response.status_code == 200
    assert response.json()["user"]["id"] == str(user.id)
    assert User.objects.count() == 1


@pytest.mark.django_db
def test_an_existing_creator_signs_in_whatever_the_email_case(
    api_client: APIClient, google: dict
) -> None:
    google["email"] = "LYES@example.com"
    user = UserFactory(email="lyes@example.com", is_email_verified=True)

    response = continue_with_google(api_client, time_zone="Europe/Paris")

    assert response.status_code == 200
    assert response.json()["user"]["id"] == str(user.id)
    user.refresh_from_db()
    assert user.check_password("correct horse")
    assert user.time_zone == "UTC"  # only set when the account is created


@pytest.mark.django_db
def test_google_takes_over_an_unverified_account_from_its_password(
    api_client: APIClient,
) -> None:
    """Someone may have registered this address without owning it."""
    user = UserFactory(email="lyes@example.com", is_email_verified=False)

    continue_with_google(api_client)

    user.refresh_from_db()
    assert user.is_email_verified
    assert not user.has_usable_password()


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("token", "claims", "code"),
    [
        ("forged-token", {}, "invalid"),
        (GOOD_TOKEN, {"email_verified": False}, "unverified_email"),
    ],
)
def test_an_unproven_email_is_refused(
    api_client: APIClient, google: dict, token: str, claims: dict, code: str
) -> None:
    google.update(claims)

    response = continue_with_google(api_client, token)

    assert response.status_code == 400
    error = response.json()["error"]
    assert (error["code"], error["fields"]) == ("validation", {"id_token": [code]})
    assert not User.objects.exists()


@pytest.mark.django_db
def test_an_unknown_time_zone_is_refused_for_a_new_account(
    api_client: APIClient,
) -> None:
    response = continue_with_google(api_client, time_zone="Mars/Olympus")

    assert response.status_code == 400
    assert sorted(response.json()["error"]["fields"]) == ["time_zone"]


@pytest.mark.django_db
def test_a_deactivated_account_cannot_sign_in(api_client: APIClient) -> None:
    UserFactory(email="lyes@example.com", is_active=False)

    response = continue_with_google(api_client)

    assert response.status_code == 400
    assert response.json()["error"]["fields"] == {"id_token": ["deactivated"]}


@pytest.mark.django_db
def test_without_client_ids_google_sign_in_is_off(
    api_client: APIClient, settings: Any, monkeypatch: pytest.MonkeyPatch
) -> None:
    """An empty audience would make Google accept tokens meant for any app."""
    settings.GOOGLE_CLIENT_IDS = []

    def accept_any(token: str, request: object, audience: list[str]) -> dict:
        pytest.fail("Google must not be asked without our client ids")

    monkeypatch.setattr(id_token, "verify_oauth2_token", accept_any)

    response = continue_with_google(api_client)

    assert response.status_code == 400
    assert response.json()["error"]["fields"] == {"id_token": ["unavailable"]}
    assert not User.objects.exists()


@pytest.mark.django_db
def test_the_takeover_signs_the_old_holder_out(api_client: APIClient) -> None:
    UserFactory(email="lyes@example.com", is_email_verified=False)
    squatter = APIClient().post(
        "/api/v1/auth/token",
        {"email": "lyes@example.com", "password": "correct horse"},
        format="json",
    )
    refresh = squatter.json()["refresh"]

    continue_with_google(api_client)
    after = APIClient().post(
        "/api/v1/auth/token/refresh", {"refresh": refresh}, format="json"
    )

    assert after.status_code == 401
