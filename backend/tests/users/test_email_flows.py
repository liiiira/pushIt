import datetime as dt
import logging
import re

import pytest
import time_machine
from django.core import mail
from django.test import Client
from rest_framework.test import APIClient
from rest_framework_simplejwt.token_blacklist.models import BlacklistedToken

from pushit.users.models import User
from pushit.users.services import MIN_PASSWORD_LENGTH
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 12, 3, 9, 0, tzinfo=dt.UTC)
LINK = re.compile(r"https?://\S+/(verify-email|reset-password)/\S+")


def link_in(message: mail.EmailMessage) -> str:
    match = LINK.search(message.body)
    assert match, message.body
    return match.group(0)


@pytest.fixture
def browser() -> Client:
    """The creator's browser, opening a link from an email."""
    return Client()


def path_of(url: str) -> str:
    return "/" + url.split("/", 3)[3]


def signed_in_with_password(api_client: APIClient, user: User) -> APIClient:
    tokens = api_client.post(
        "/api/v1/auth/token",
        {"email": user.email, "password": "correct horse"},
        format="json",
    ).json()
    api_client.credentials(HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")
    return api_client


@pytest.mark.django_db
def test_registering_sends_a_link_that_verifies_the_email(
    api_client: APIClient, browser: Client
) -> None:
    api_client.post(
        "/api/v1/auth/register",
        {
            "name": "Lyes B.",
            "email": "lyes@example.com",
            "password": "correct horse",
            "time_zone": "UTC",
        },
        format="json",
    )

    assert len(mail.outbox) == 1
    assert mail.outbox[0].to == ["lyes@example.com"]
    page = browser.get(path_of(link_in(mail.outbox[0])))

    assert page.status_code == 200
    assert User.objects.get().is_email_verified


@pytest.mark.django_db
def test_a_verification_link_works_once(api_client: APIClient, browser: Client) -> None:
    user = UserFactory()
    signed_in_with_password(api_client, user).post("/api/v1/auth/verification/resend")
    path = path_of(link_in(mail.outbox[0]))

    browser.get(path)
    again = browser.get(path)

    assert again.status_code == 400


@pytest.mark.django_db
def test_a_tampered_link_verifies_nothing(
    api_client: APIClient, browser: Client
) -> None:
    user = UserFactory()
    signed_in_with_password(api_client, user).post("/api/v1/auth/verification/resend")

    page = browser.get(path_of(link_in(mail.outbox[0]))[:-3] + "xyz/")

    assert page.status_code == 400
    user.refresh_from_db()
    assert not user.is_email_verified


@pytest.mark.django_db
def test_resend_waits_a_minute_between_emails(api_client: APIClient) -> None:
    api = signed_in_with_password(api_client, UserFactory())

    first = api.post("/api/v1/auth/verification/resend")
    second = api.post("/api/v1/auth/verification/resend")

    assert first.status_code == 204
    assert second.status_code == 429
    assert second.json()["error"]["code"] == "throttled"
    assert len(mail.outbox) == 1


@pytest.mark.django_db
def test_resend_sends_nothing_once_verified(api_client: APIClient) -> None:
    api = signed_in_with_password(api_client, UserFactory(is_email_verified=True))

    response = api.post("/api/v1/auth/verification/resend")

    assert response.status_code == 204
    assert mail.outbox == []


@pytest.mark.django_db
def test_password_reset_answers_the_same_for_unknown_emails(
    api_client: APIClient,
) -> None:
    response = api_client.post(
        "/api/v1/auth/password-reset", {"email": "nobody@example.com"}, format="json"
    )

    assert response.status_code == 204
    assert mail.outbox == []


@pytest.mark.django_db
def test_password_reset_link_sets_a_new_password_once(
    api_client: APIClient, browser: Client
) -> None:
    user = UserFactory(email="lyes@example.com")
    signed_in_with_password(APIClient(), user)  # an outstanding refresh token
    api_client.post(
        "/api/v1/auth/password-reset", {"email": "LYES@example.com"}, format="json"
    )
    path = path_of(link_in(mail.outbox[0]))

    form = browser.get(path)
    too_short = browser.post(path, {"password": "short"})
    done = browser.post(path, {"password": "a new long password"})
    reused = browser.get(path)

    assert form.status_code == 200
    assert too_short.status_code == 400
    assert f"at least {MIN_PASSWORD_LENGTH} characters" in too_short.content.decode()
    assert done.status_code == 200
    assert reused.status_code == 400
    user.refresh_from_db()
    assert user.check_password("a new long password")
    assert BlacklistedToken.objects.filter(token__user=user).exists()


@pytest.mark.django_db
def test_password_reset_sends_at_most_one_email_a_minute(api_client: APIClient) -> None:
    UserFactory(email="lyes@example.com")
    body = {"email": "lyes@example.com"}

    with time_machine.travel(NOW, tick=False) as clock:
        first = api_client.post("/api/v1/auth/password-reset", body, format="json")
        second = api_client.post("/api/v1/auth/password-reset", body, format="json")
        clock.shift(dt.timedelta(seconds=61))
        third = api_client.post("/api/v1/auth/password-reset", body, format="json")

    assert [first.status_code, second.status_code, third.status_code] == [204] * 3
    assert len(mail.outbox) == 2


@pytest.mark.django_db
def test_the_reset_form_works_with_csrf_checks_on(api_client: APIClient) -> None:
    UserFactory(email="lyes@example.com")
    api_client.post(
        "/api/v1/auth/password-reset", {"email": "lyes@example.com"}, format="json"
    )
    path = path_of(link_in(mail.outbox[0]))
    browser = Client(enforce_csrf_checks=True)

    browser.get(path)
    token = browser.cookies["csrftoken"].value
    done = browser.post(
        path, {"password": "a new long password", "csrfmiddlewaretoken": token}
    )

    assert done.status_code == 200


@pytest.mark.django_db
def test_the_logs_never_hold_the_token_of_an_email_link(
    api_client: APIClient, browser: Client, caplog: pytest.LogCaptureFixture
) -> None:
    """A refused reset form is a 400, which Django logs with its path."""
    UserFactory(email="lyes@example.com")
    api_client.post(
        "/api/v1/auth/password-reset", {"email": "lyes@example.com"}, format="json"
    )
    path = path_of(link_in(mail.outbox[0]))
    uid, token = path.strip("/").split("/")[1:]

    with caplog.at_level(logging.WARNING):
        refused = browser.post(path, {"password": "short"})

    assert refused.status_code == 400
    assert "/reset-password/" in caplog.text
    assert token not in caplog.text
    assert uid not in caplog.text
