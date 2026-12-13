import pytest
from rest_framework.test import APIClient

from pushit.users.models import User
from tests.contract import assert_shape
from tests.users.factories import UserFactory

PASSWORD = "correct horse"


def check_misses_once(monkeypatch: pytest.MonkeyPatch) -> None:
    """The first lookup of the email misses: the other request commits just after."""
    lookup = User.objects.filter
    calls: list[None] = []

    def missing_first(*args, **kwargs):
        calls.append(None)
        return User.objects.none() if len(calls) == 1 else lookup(*args, **kwargs)

    monkeypatch.setattr(User.objects, "filter", missing_first)


def register(client: APIClient, **overrides) -> dict:
    body = {
        "name": "Lyes B.",
        "email": "lyes@example.com",
        "password": PASSWORD,
        "time_zone": "Africa/Algiers",
    } | overrides
    return client.post("/api/v1/auth/register", body, format="json")


def sign_in(client: APIClient, email: str, password: str = PASSWORD):
    return client.post(
        "/api/v1/auth/token", {"email": email, "password": password}, format="json"
    )


def authed(client: APIClient, access: str) -> APIClient:
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {access}")
    return client


def fields_of(response) -> list[str]:
    return sorted(response.json()["error"].get("fields", {}))


@pytest.mark.django_db
def test_register_returns_tokens_and_an_unverified_user(api_client) -> None:
    response = register(api_client)

    assert response.status_code == 201
    assert_shape(response.json(), "auth_tokens.json")
    assert response.json()["user"]["is_email_verified"] is False
    assert User.objects.get().time_zone == "Africa/Algiers"


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("overrides", "field"),
    [
        ({"name": "  "}, "name"),
        ({"email": "not-an-email"}, "email"),
        ({"password": "short"}, "password"),
        ({"time_zone": "Mars/Olympus"}, "time_zone"),
    ],
)
def test_register_rejects_bad_fields(api_client, overrides, field) -> None:
    response = register(api_client, **overrides)

    assert response.status_code == 400
    assert response.json()["error"]["code"] == "validation"
    assert fields_of(response) == [field]


@pytest.mark.django_db
def test_registering_works_while_the_email_provider_is_down(
    api_client: APIClient, settings
) -> None:
    """A 500 would leave the account made, and trying again `taken`."""
    settings.EMAIL_BACKEND = "tests.users.refusing_mail.RefusingBackend"

    response = register(api_client)

    assert response.status_code == 201
    assert User.objects.filter(email="lyes@example.com").exists()


@pytest.mark.django_db
def test_an_email_registers_once_whatever_its_case(api_client) -> None:
    register(api_client)

    response = register(api_client, email="LYES@Example.com")

    assert response.status_code == 400
    assert fields_of(response) == ["email"]


@pytest.mark.django_db
def test_two_sign_ups_at_once_with_one_email_refuse_the_later(
    api_client, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Both pass the check; the database's unique email refuses one: not a 500."""
    UserFactory(email="LYES@example.com")
    check_misses_once(monkeypatch)

    response = register(api_client)

    assert response.status_code == 400
    assert fields_of(response) == ["email"]
    assert User.objects.count() == 1


@pytest.mark.django_db
def test_sign_in_by_email_in_any_case(api_client) -> None:
    UserFactory(email="lyes@example.com")

    response = sign_in(api_client, "Lyes@EXAMPLE.com")

    assert response.status_code == 200
    assert_shape(response.json(), "auth_tokens.json")


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("email", "password"),
    [("lyes@example.com", "wrong password"), ("nobody@example.com", PASSWORD)],
)
def test_a_wrong_pair_is_a_validation_error(api_client, email, password) -> None:
    UserFactory(email="lyes@example.com")

    response = sign_in(api_client, email, password)

    assert response.status_code == 400
    error = response.json()["error"]
    # The same for both: which of the two is wrong is not given away.
    assert (error["code"], error["fields"]) == (
        "validation",
        {"password": ["mismatch"]},
    )


@pytest.mark.django_db
def test_me_needs_a_token(api_client) -> None:
    response = api_client.get("/api/v1/me")

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "unauthorized"


@pytest.mark.django_db
def test_me_returns_the_signed_in_user(api_client) -> None:
    UserFactory(email="lyes@example.com", is_email_verified=True)
    access = sign_in(api_client, "lyes@example.com").json()["access"]

    response = authed(api_client, access).get("/api/v1/me")

    assert response.status_code == 200
    assert_shape(response.json(), "me.json")
    assert response.json()["email"] == "lyes@example.com"


@pytest.mark.django_db
def test_patch_me_changes_the_time_zone(api_client) -> None:
    user = UserFactory(email="lyes@example.com")
    access = sign_in(api_client, "lyes@example.com").json()["access"]
    client = authed(api_client, access)

    ok = client.patch("/api/v1/me", {"time_zone": "Europe/Paris"}, format="json")
    bad = client.patch("/api/v1/me", {"time_zone": "Nowhere/Land"}, format="json")

    assert ok.status_code == 200
    assert bad.status_code == 400
    user.refresh_from_db()
    assert user.time_zone == "Europe/Paris"


@pytest.mark.django_db
def test_refresh_rotates_and_the_old_refresh_stops_working(api_client) -> None:
    UserFactory(email="lyes@example.com")
    first = sign_in(api_client, "lyes@example.com").json()["refresh"]

    rotated = api_client.post(
        "/api/v1/auth/token/refresh", {"refresh": first}, format="json"
    )
    reused = api_client.post(
        "/api/v1/auth/token/refresh", {"refresh": first}, format="json"
    )

    assert rotated.status_code == 200
    assert_shape(rotated.json(), "auth_refresh.json")
    assert reused.status_code == 401


@pytest.mark.django_db
def test_sign_out_ends_the_refresh_token(api_client) -> None:
    UserFactory(email="lyes@example.com")
    tokens = sign_in(api_client, "lyes@example.com").json()
    client = authed(api_client, tokens["access"])

    body = {"refresh": tokens["refresh"]}
    out = client.post("/api/v1/auth/sign-out", body, format="json")
    after = client.post("/api/v1/auth/token/refresh", body, format="json")

    assert out.status_code == 204
    assert after.status_code == 401


@pytest.mark.django_db
def test_delete_me_deletes_the_account(api_client) -> None:
    UserFactory(email="lyes@example.com")
    access = sign_in(api_client, "lyes@example.com").json()["access"]

    response = authed(api_client, access).delete("/api/v1/me")

    assert response.status_code == 204
    assert not User.objects.exists()
    assert authed(APIClient(), access).get("/api/v1/me").status_code == 401


@pytest.mark.django_db
def test_sign_out_needs_only_the_refresh_token(api_client) -> None:
    """The access token may have expired; the refresh token is the credential."""
    UserFactory(email="lyes@example.com")
    refresh = sign_in(api_client, "lyes@example.com").json()["refresh"]
    body = {"refresh": refresh}

    out = APIClient().post("/api/v1/auth/sign-out", body, format="json")
    after = api_client.post("/api/v1/auth/token/refresh", body, format="json")

    assert out.status_code == 204
    assert after.status_code == 401
