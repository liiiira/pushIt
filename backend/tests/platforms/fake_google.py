"""Google as the YouTube adapter sees it: its sign-in, the YouTube Data API
and our storage, answering over a fake HTTP client. It keeps state, so a test
checks what is on YouTube, not which calls were made.

`fail` queues an answer, or an exception, for the next call to an address.
"""

from dataclasses import dataclass, field

import requests

from tests.platforms.fake_http import (
    VIDEO_URL,
    Failures,
    answer,
    query_of,
    stored_video,
)

__all__ = ["VIDEO_URL", "FakeGoogle", "answer", "query_of", "refusal"]

TOKEN = "https://oauth2.googleapis.com/token"
REVOKE = "https://oauth2.googleapis.com/revoke"
API = "https://youtube.googleapis.com/youtube/v3"
UPLOAD = "https://youtube.googleapis.com/upload/youtube/v3/videos"

YOUTUBE_SCOPE = "https://www.googleapis.com/auth/youtube"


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
class FakeGoogle(Failures):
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
    _tokens: int = 0

    @property
    def finished(self) -> list[str]:
        """The videos YouTube has whole. An unfinished upload has one too, that
        nobody can watch."""
        return [
            upload.video_id
            for upload in self.uploads.values()
            if len(upload.received) == upload.size
        ]

    def _answer(self, method: str, url: str, kwargs: dict) -> requests.Response:
        if url == TOKEN:
            return self._token(kwargs["data"])
        if url == REVOKE:
            self.revoked.append(kwargs["data"]["token"])
            return answer(200)
        if url == VIDEO_URL:
            return stored_video(self.video, kwargs.get("headers", {}))
        return self._youtube(method, url, kwargs)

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
