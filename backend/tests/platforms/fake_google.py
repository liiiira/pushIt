"""Google as the YouTube adapter sees it: its sign-in, the YouTube Data API
and our storage, answering over a fake HTTP client. It keeps state, so a test
checks what is on YouTube, not which calls were made.

`fail` queues an answer, or an exception, for the next call to an address.
"""

import io
import json
from collections.abc import Mapping
from dataclasses import dataclass, field
from typing import Any
from urllib.parse import parse_qs, urlsplit

import requests

TOKEN = "https://oauth2.googleapis.com/token"
REVOKE = "https://oauth2.googleapis.com/revoke"
API = "https://youtube.googleapis.com/youtube/v3"
UPLOAD = "https://youtube.googleapis.com/upload/youtube/v3/videos"
VIDEO_URL = "https://storage.example/videos/tour.mp4?signature=s3cret"

YOUTUBE_SCOPE = "https://www.googleapis.com/auth/youtube"


def answer(
    status: int, body: Any = None, headers: Mapping[str, str] | None = None
) -> requests.Response:
    response = requests.Response()
    response.status_code = status
    data = body if isinstance(body, bytes) else json.dumps(body or {}).encode()
    response.raw = io.BytesIO(data)
    response.headers.update(headers or {})
    return response


def refusal(status: int, reason: str) -> requests.Response:
    """An error as the YouTube Data API words it."""
    errors = [{"reason": reason, "domain": "youtube"}]
    return answer(status, {"error": {"code": status, "errors": errors}})


@dataclass
class Upload:
    body: dict
    size: int
    video_id: str
    received: bytes = b""


@dataclass
class Failure:
    method: str
    url: str
    result: requests.Response | Exception
    after_it_worked: bool
    skip: int


@dataclass
class FakeGoogle:
    video: bytes = b"0123456789"
    channel: dict | None = field(
        default_factory=lambda: {
            "id": "UC1",
            "snippet": {"title": "Lyes makes", "customUrl": "@lyes.makes"},
        }
    )
    # What the token endpoint adds to, or replaces in, an exchange's answer.
    grant: dict = field(default_factory=dict)
    videos: dict[str, dict] = field(default_factory=dict)
    uploads: dict[str, Upload] = field(default_factory=dict)
    revoked: list[str] = field(default_factory=list)
    calls: list[tuple[str, str, dict]] = field(default_factory=list)
    _failures: list[Failure] = field(default_factory=list)
    _tokens: int = 0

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
        `after_it_worked`: Google did what was asked, then its answer was lost."""
        self._failures.append(Failure(method, url, result, after_it_worked, skip))

    @property
    def finished(self) -> list[str]:
        """The videos YouTube has whole. An unfinished upload has one too, that
        nobody can watch."""
        return [
            upload.video_id
            for upload in self.uploads.values()
            if len(upload.received) == upload.size
        ]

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

    def _next_failure(self, method: str, url: str) -> Failure | None:
        for failure in self._failures:
            if failure.method == method and url.startswith(failure.url):
                if failure.skip == 0:
                    self._failures.remove(failure)
                    return failure
                failure.skip -= 1
        return None

    def _answer(self, method: str, url: str, kwargs: dict) -> requests.Response:
        if url == TOKEN:
            return self._token(kwargs["data"])
        if url == REVOKE:
            self.revoked.append(kwargs["data"]["token"])
            return answer(200)
        if url == VIDEO_URL:
            return self._stored_video(kwargs.get("headers", {}))
        return self._youtube(method, url, kwargs)

    def _stored_video(self, headers: dict) -> requests.Response:
        assert set(headers) <= {"Range"}, "the storage must not see Google's token"
        if "Range" not in headers:
            return answer(200, self.video, {"Content-Length": str(len(self.video))})
        start = int(headers["Range"].removeprefix("bytes=").removesuffix("-"))
        rest = self.video[start:]
        assert rest, "the storage answers 416"
        return answer(206, rest, {"Content-Length": str(len(rest))})

    def _youtube(self, method: str, url: str, kwargs: dict) -> requests.Response:
        bearer = kwargs["headers"]["Authorization"]
        assert bearer.startswith("Bearer access-"), bearer
        if url == UPLOAD:
            return self._start_upload(kwargs)
        if url in self.uploads:
            return self._receive(self.uploads[url], kwargs)
        if url == f"{API}/channels":
            return answer(200, {"items": [self.channel] if self.channel else []})
        assert url == f"{API}/videos", url
        return self._videos(method, kwargs)

    def _token(self, data: dict) -> requests.Response:
        assert (data["client_id"], data["client_secret"]) == ("client", "secret")
        self._tokens += 1
        body = {"access_token": f"access-{self._tokens}", "expires_in": 3599}
        if data["grant_type"] == "authorization_code":
            body |= {"refresh_token": "refresh-1", "scope": YOUTUBE_SCOPE}
            body |= self.grant
        return answer(200, {k: v for k, v in body.items() if v is not None})

    def _start_upload(self, kwargs: dict) -> requests.Response:
        assert kwargs["params"]["uploadType"] == "resumable"
        url = f"{UPLOAD}?upload_id={len(self.uploads) + 1}"
        size = int(kwargs["headers"]["X-Upload-Content-Length"])
        video_id = f"video-{len(self.uploads) + 1}"
        self.uploads[url] = Upload(kwargs["json"], size, video_id)
        # The real one lists the video now, before its first byte: a second
        # upload is a second video, whatever came of the first (seen on
        # 15 December 2026).
        self.videos[video_id] = {
            "id": video_id,
            "snippet": {"categoryId": "22", **kwargs["json"]["snippet"]},
            "status": {"uploadStatus": "uploaded", **kwargs["json"]["status"]},
            "statistics": {"viewCount": "0"},
        }
        return answer(200, headers={"Location": url})

    def _receive(self, upload: Upload, kwargs: dict) -> requests.Response:
        span, _, total = (
            kwargs["headers"]["Content-Range"].removeprefix("bytes ").partition("/")
        )
        assert int(total) == upload.size
        if span != "*" and len(upload.received) < upload.size:
            start, _, end = span.partition("-")
            assert int(start) == len(upload.received)
            upload.received += kwargs["data"]
            assert int(end) == len(upload.received) - 1
        if len(upload.received) < upload.size:
            kept = f"bytes=0-{len(upload.received) - 1}" if upload.received else None
            return answer(308, headers={"Range": kept} if kept else {})
        return answer(200, {"id": upload.video_id})

    def _videos(self, method: str, kwargs: dict) -> requests.Response:
        if method == "PUT":
            body = kwargs["json"]
            assert body["snippet"]["title"], "YouTube requires it"
            assert body["snippet"]["categoryId"], "YouTube requires it"
            # An update replaces the whole part.
            self.videos[body["id"]]["snippet"] = body["snippet"]
            return answer(200, self.videos[body["id"]])
        video_id = kwargs["params"]["id"]
        if method == "DELETE":
            if self.videos.pop(video_id, None) is None:
                return refusal(404, "videoNotFound")
            return answer(204)
        found = self.videos.get(video_id)
        return answer(200, {"items": [found] if found else []})


def query_of(url: str) -> dict[str, str]:
    return {key: values[0] for key, values in parse_qs(urlsplit(url).query).items()}
