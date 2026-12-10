"""Firebase Cloud Messaging, HTTP v1 (docs/API.md §4.4, Push).

Only the HTTP call is faked: FCM is the edge of the system.
"""

import json
from pathlib import Path
from typing import Any, ClassVar

import pytest
import requests
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

from pushit.activity import push
from pushit.activity.models import Device
from pushit.activity.push import (
    FcmSender,
    PushRefusedError,
    TokenGoneError,
    TryLaterError,
)
from tests.users.factories import UserFactory

DATA = {"kind": "published", "post_id": "p1", "platform_count": "3"}


class _Response:
    def __init__(self, status: int, error_code: str = "") -> None:
        self.status_code = status
        details = [{"errorCode": error_code}] if error_code else []
        self._body = {"error": {"code": status, "details": details}}
        self.text = json.dumps(self._body)

    def json(self) -> dict:
        return self._body


class _Session:
    """Answers every post with [response], or raises [error]."""

    def __init__(
        self, response: _Response | None = None, error: Exception | None = None
    ) -> None:
        self.response = response or _Response(200)
        self.error = error
        self.posts: list[tuple[str, Any]] = []

    def post(self, url: str, *, json: Any, timeout: float) -> _Response:
        self.posts.append((url, json))
        if self.error is not None:
            raise self.error
        return self.response


def sender(session: _Session) -> FcmSender:
    return FcmSender(session=session, project_id="pushit-test")


def test_sends_a_data_only_high_priority_message_to_the_device() -> None:
    session = _Session()

    sender(session).send("phone", DATA)

    assert session.posts == [
        (
            "https://fcm.googleapis.com/v1/projects/pushit-test/messages:send",
            {
                "message": {
                    "token": "phone",
                    "data": DATA,
                    "android": {"priority": "high"},
                }
            },
        )
    ]


def test_a_token_fcm_no_longer_knows_is_gone() -> None:
    session = _Session(_Response(404, "UNREGISTERED"))

    with pytest.raises(TokenGoneError):
        sender(session).send("phone", DATA)


@pytest.mark.parametrize(
    "answer",
    [
        _Response(429, "QUOTA_EXCEEDED"),
        _Response(500, "INTERNAL"),
        _Response(503, "UNAVAILABLE"),
    ],
    ids=["quota", "internal", "unavailable"],
)
def test_a_busy_fcm_is_asked_again_later(answer: _Response) -> None:
    with pytest.raises(TryLaterError):
        sender(_Session(answer)).send("phone", DATA)


def test_a_lost_connection_is_tried_again_later() -> None:
    session = _Session(error=requests.ConnectionError("reset"))

    with pytest.raises(TryLaterError):
        sender(session).send("phone", DATA)


def test_a_refused_message_says_why_and_keeps_the_device() -> None:
    """INVALID_ARGUMENT may be the payload, not the token: never a reason to
    forget the device."""
    session = _Session(_Response(400, "INVALID_ARGUMENT"))

    with pytest.raises(PushRefusedError, match="400"):
        sender(session).send("phone", DATA)


def test_signs_in_with_the_service_account_file(tmp_path: Path, settings) -> None:
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    pem = key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()
    credentials = tmp_path / "firebase-service-account.json"
    credentials.write_text(
        json.dumps(
            {
                "type": "service_account",
                "project_id": "pushit-from-file",
                "private_key_id": "k1",
                "private_key": pem,
                "client_email": "fcm@pushit-from-file.iam.gserviceaccount.com",
                "client_id": "1",
                "token_uri": "https://oauth2.googleapis.com/token",
            }
        )
    )
    settings.FCM_CREDENTIALS_FILE = str(credentials)

    fcm = FcmSender()

    assert fcm.url.endswith("/projects/pushit-from-file/messages:send")
    assert fcm.scopes == ("https://www.googleapis.com/auth/firebase.messaging",)


class _GoneSender:
    def send(self, token: str, data: dict[str, str]) -> None:
        raise TokenGoneError(token)


class _CountingSender:
    tokens: ClassVar[list[str]] = []

    def send(self, token: str, data: dict[str, str]) -> None:
        _CountingSender.tokens.append(token)


@pytest.mark.django_db
class TestSendPush:
    def test_a_device_whose_token_is_gone_is_forgotten(self, settings) -> None:
        settings.PUSH_SENDER = "tests.activity.test_fcm._GoneSender"
        user = UserFactory()
        Device.objects.create(user=user, fcm_token="old-phone")
        Device.objects.create(user=user, fcm_token="tablet")

        push.send_push("old-phone", DATA)

        assert list(Device.objects.values_list("fcm_token", flat=True)) == ["tablet"]

    def test_sends_to_one_device(self, settings) -> None:
        settings.PUSH_SENDER = "tests.activity.test_fcm._CountingSender"
        _CountingSender.tokens.clear()

        push.send_push("phone", DATA)

        assert _CountingSender.tokens == ["phone"]

    def test_fcm_being_busy_is_retried_with_backoff(self) -> None:
        assert TryLaterError in push.send_push.autoretry_for
        assert push.send_push.retry_backoff
