"""What the fake platforms share: answers, failures on demand, our storage."""

import io
import json
from collections.abc import Mapping
from dataclasses import dataclass, field
from typing import Any
from urllib.parse import parse_qs, urlsplit

import requests

VIDEO_URL = "https://storage.example/videos/tour.mp4?signature=s3cret"


def answer(
    status: int, body: Any = None, headers: Mapping[str, str] | None = None
) -> requests.Response:
    response = requests.Response()
    response.status_code = status
    data = body if isinstance(body, bytes) else json.dumps(body or {}).encode()
    response.raw = io.BytesIO(data)
    response.headers.update(headers or {})
    return response


def stored_video(video: bytes, headers: Mapping[str, str]) -> requests.Response:
    assert set(headers) <= {"Range"}, "the storage must not see the platform's token"
    if "Range" not in headers:
        return answer(200, video, {"Content-Length": str(len(video))})
    start = int(headers["Range"].removeprefix("bytes=").removesuffix("-"))
    rest = video[start:]
    assert rest, "the storage answers 416"
    return answer(206, rest, {"Content-Length": str(len(rest))})


def query_of(url: str) -> dict[str, str]:
    return {key: values[0] for key, values in parse_qs(urlsplit(url).query).items()}


@dataclass
class Failure:
    method: str
    url: str
    result: requests.Response | Exception
    after_it_worked: bool
    skip: int


@dataclass
class Failures:
    """An HTTP client whose calls a test can break. A fake platform adds
    `_answer`."""

    calls: list[tuple[str, str, dict]] = field(default_factory=list, kw_only=True)
    _failures: list[Failure] = field(default_factory=list, kw_only=True)
    # How many more parts of an upload arrive before the connection drops.
    cut_after: int | None = field(default=None, kw_only=True)

    def fail(
        self,
        method: str,
        url: str,
        result: requests.Response | Exception,
        *,
        after_it_worked: bool = False,
        skip: int = 0,
    ) -> None:
        """The next such call fails, or the one after `skip` others.
        `after_it_worked`: the platform did what was asked, then its answer
        was lost."""
        self._failures.append(Failure(method, url, result, after_it_worked, skip))

    def calls_to(self, method: str, url: str) -> list[dict]:
        return [k for m, u, k in self.calls if m == method and u.startswith(url)]

    def request(self, method: str, url: str, **kwargs: Any) -> requests.Response:
        assert kwargs.get("timeout"), f"{method} {url} would wait for ever"
        self.calls.append((method, url, kwargs))
        failure = self._next_failure(method, url)
        if failure is None:
            return self._answer(method, url, kwargs)
        if failure.after_it_worked:
            self._answer(method, url, kwargs)
        if isinstance(failure.result, Exception):
            raise failure.result
        return failure.result

    def after_a_part(self) -> None:
        if self.cut_after is None:
            return
        self.cut_after -= 1
        if self.cut_after == 0:
            self.cut_after = None
            message = "the connection dropped"
            raise requests.ConnectionError(message)

    def _answer(self, method: str, url: str, kwargs: dict) -> requests.Response:
        raise NotImplementedError

    def _next_failure(self, method: str, url: str) -> Failure | None:
        for failure in self._failures:
            if failure.method == method and url.startswith(failure.url):
                if failure.skip == 0:
                    self._failures.remove(failure)
                    return failure
                failure.skip -= 1
        return None
