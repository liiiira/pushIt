"""Calls to a platform's HTTP API: whatever goes wrong is a PlatformError,
the only error publishing and renewal expect. Its message never quotes the
request or the answer's text: both may hold a token or a signed link."""

from http import HTTPStatus
from typing import Any, Protocol

import requests

from pushit.platforms.adapter import PlatformError
from pushit.platforms.choices import TargetFailureReason

# Seconds to connect, then between two bytes of the answer.
TIMEOUT = (10, 60)


class Http(Protocol):
    """The `requests` module, a Session, or a test's fake."""

    def request(self, method: str, url: str, **kwargs: Any) -> requests.Response: ...


def send(http: Http, method: str, url: str, **kwargs: Any) -> requests.Response:
    """The answer, whatever its status; `network` when there is none."""
    try:
        return http.request(method, url, timeout=TIMEOUT, **kwargs)
    except requests.RequestException as error:
        raise no_answer(error) from None


def no_answer(error: requests.RequestException) -> PlatformError:
    return PlatformError(TargetFailureReason.NETWORK, type(error).__name__)


def is_outage(response: requests.Response) -> bool:
    """Busy or down: the same call may work in a minute."""
    return (
        response.status_code == HTTPStatus.TOO_MANY_REQUESTS
        or response.status_code >= HTTPStatus.INTERNAL_SERVER_ERROR
    )


def json_of(response: requests.Response) -> dict[str, Any]:
    """The answer's JSON object, or {} when it is none."""
    try:
        body = response.json()
    except requests.JSONDecodeError:
        return {}
    except requests.RequestException as error:
        raise no_answer(error) from None
    return body if isinstance(body, dict) else {}
