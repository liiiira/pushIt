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


def open_video(http: Http, url: str, start: int = 0) -> requests.Response:
    """Our own copy of the video, streamed, from the byte `start` on."""
    part = {"headers": {"Range": f"bytes={start}-"}} if start else {}
    response = send(http, "GET", url, stream=True, **part)
    if is_outage(response):
        message = f"The storage answered {response.status_code}."
        raise PlatformError(TargetFailureReason.NETWORK, message)
    expected = HTTPStatus.PARTIAL_CONTENT if start else HTTPStatus.OK
    if response.status_code != expected or "Content-Length" not in response.headers:
        message = f"No video in the storage ({response.status_code})."
        raise PlatformError(TargetFailureReason.UNKNOWN, message)
    return response


class VideoBody:
    """An open video as a request's body: read as it is sent, never whole, and
    with a length, so it isn't sent chunked. With a size, only the next that
    many bytes: one part of an upload in parts."""

    def __init__(self, video: requests.Response, size: int | None = None) -> None:
        self._video = video
        self._size = int(video.headers["Content-Length"]) if size is None else size
        self._left = self._size

    def __len__(self) -> int:
        return self._size

    def read(self, size: int = -1) -> bytes:
        if not self._left:
            return b""
        part = self._video.raw.read(self._left if size < 0 else min(size, self._left))
        self._left -= len(part)
        if not part and self._left:
            message = "The video ended before its size."
            raise requests.ConnectionError(message)
        return part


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
