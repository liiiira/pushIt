"""Sending pushes to a creator's devices (docs/API.md §4.4, Push).

settings.PUSH_SENDER names the sender class: LogSender writes each push to
the log (development), FcmSender sends it with Firebase Cloud Messaging.
"""

import functools
import logging
from http import HTTPStatus
from typing import Any, Protocol

import requests
from celery import shared_task
from django.conf import settings
from django.utils.module_loading import import_string
from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

from pushit.activity.models import Device

logger = logging.getLogger(__name__)


class TokenGoneError(Exception):
    """The device no longer takes pushes (FCM: UNREGISTERED)."""


class TryLaterError(Exception):
    """FCM could not take the message now (busy, down, unreachable)."""


class PushRefusedError(Exception):
    """FCM refused the message itself: the payload or our credentials."""


class PushSender(Protocol):
    def send(self, token: str, data: dict[str, str]) -> None:
        """Sends a data-only, high-priority message to the device."""


class LogSender:
    """Development: logs the push. The token stays out of the log."""

    def send(self, token: str, data: dict[str, str]) -> None:
        logger.info("push %s to device …%s: %s", data.get("kind"), token[-6:], data)


FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
_FCM_SEND = "https://fcm.googleapis.com/v1/projects/{project}/messages:send"
_TRY_LATER = frozenset(
    {
        HTTPStatus.TOO_MANY_REQUESTS,
        HTTPStatus.INTERNAL_SERVER_ERROR,
        HTTPStatus.BAD_GATEWAY,
        HTTPStatus.SERVICE_UNAVAILABLE,
        HTTPStatus.GATEWAY_TIMEOUT,
    }
)
_TIMEOUT_SECONDS = 10


class FcmSender:
    """Firebase Cloud Messaging, HTTP v1, signed in with the service account
    in settings.FCM_CREDENTIALS_FILE (Firebase console, Project settings,
    Service accounts). Data-only and high priority, as the app expects."""

    scopes = (FCM_SCOPE,)

    def __init__(self, *, session: Any = None, project_id: str = "") -> None:
        if session is None:
            session, project_id = _fcm_session(settings.FCM_CREDENTIALS_FILE)
        self._session = session
        self.url = _FCM_SEND.format(project=project_id)

    def send(self, token: str, data: dict[str, str]) -> None:
        message = {"token": token, "data": data, "android": {"priority": "high"}}
        try:
            response = self._session.post(
                self.url, json={"message": message}, timeout=_TIMEOUT_SECONDS
            )
        except requests.RequestException as error:
            raise TryLaterError(str(error)) from error
        if response.status_code == HTTPStatus.OK:
            return
        code = _error_code(response)
        if response.status_code == HTTPStatus.NOT_FOUND or code == "UNREGISTERED":
            raise TokenGoneError(code or "404")
        if response.status_code in _TRY_LATER:
            raise TryLaterError(f"{response.status_code} {code}")
        message = f"FCM refused the message: {response.status_code} {code}"
        raise PushRefusedError(message)


@functools.cache
def _fcm_session(credentials_file: str) -> tuple[AuthorizedSession, str]:
    """One signed-in session per worker; it renews its access token."""
    credentials = service_account.Credentials.from_service_account_file(
        credentials_file, scopes=FcmSender.scopes
    )
    return AuthorizedSession(credentials), credentials.project_id


def _error_code(response: Any) -> str:
    """FCM's own code (UNREGISTERED, QUOTA_EXCEEDED…), or "" without one."""
    try:
        details = response.json()["error"]["details"]
    except (ValueError, KeyError, TypeError):
        return ""
    codes = [d.get("errorCode") for d in details if isinstance(d, dict)]
    return next((code for code in codes if code), "")


def sender() -> PushSender:
    return import_string(settings.PUSH_SENDER)()


@shared_task(autoretry_for=(TryLaterError,), retry_backoff=True, max_retries=6)
def send_push(token: str, data: dict[str, str]) -> None:
    """One message to one device, so a retry never repeats another's. A
    device FCM no longer knows is forgotten. Its own module, not tasks:
    services queues it, and tasks imports services."""
    try:
        sender().send(token, data)
    except TokenGoneError:
        Device.objects.filter(fcm_token=token).delete()
