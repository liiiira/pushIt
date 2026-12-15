"""Meta as the Instagram adapter sees it: its sign-in, the Graph API, the
upload host and our storage, answering over a fake HTTP client. It keeps
state, so a test checks what is on Instagram, not which calls were made.

What it does was seen on the real one on 15 December 2026, its errors' words
included. `fail` queues an answer, or an exception, for the next call to an
address.
"""

from dataclasses import dataclass, field
from typing import Any

import requests

from tests.platforms.fake_http import VIDEO_URL, Failures, answer, stored_video

GRAPH = "https://graph.facebook.com/v27.0"
TOKEN = f"{GRAPH}/oauth/access_token"
UPLOAD = "https://rupload.facebook.com/ig-api-upload/v27.0"
PERMISSIONS = f"{GRAPH}/me/permissions"
ACCOUNTS = f"{GRAPH}/me/assigned_instagram_accounts"
ACCOUNT = "17841400000000000"
PUBLISH = f"{GRAPH}/{ACCOUNT}/media_publish"

GRANTED = (
    "instagram_basic",
    "instagram_content_publish",
    "instagram_manage_insights",
    "instagram_manage_contents",
)


def refusal(status: int, code: int, subcode: int | None = None) -> requests.Response:
    """An error as the Graph API words it."""
    error = {"message": "No.", "type": "OAuthException", "code": code}
    if subcode is not None:
        error["error_subcode"] = subcode
    return answer(status, {"error": error})


def _unknown_object() -> requests.Response:
    return refusal(400, 100, 33)


@dataclass
class Container:
    """A post being made: nobody sees it until it is published."""

    caption: str
    thumb_offset: str
    size: int | None = None
    received: bytes = b""
    status: str = "IN_PROGRESS"
    media_id: str | None = None


@dataclass
class FakeMeta(Failures):
    video: bytes = b"0123456789"
    accounts: list[dict] = field(
        default_factory=lambda: [{"id": ACCOUNT, "username": "lyes.makes"}]
    )
    name: str | None = "Lyes makes"
    granted: tuple[str, ...] = GRANTED
    # What the token endpoint adds to its answer.
    grant: dict = field(default_factory=dict)
    # What a container becomes once it has the whole video.
    becomes: str = "FINISHED"
    containers: dict[str, Container] = field(default_factory=dict)
    # What is on Instagram.
    media: dict[str, dict] = field(default_factory=dict)
    revoked: list[str] = field(default_factory=list)

    def _answer(self, method: str, url: str, kwargs: dict) -> requests.Response:
        if url == VIDEO_URL:
            return stored_video(self.video, kwargs.get("headers", {}))
        if url == TOKEN:
            return self._token(kwargs["data"])
        sign_in = kwargs["headers"]["Authorization"].split(" ")[1]
        assert sign_in.startswith("system-user-"), sign_in
        if sign_in in self.revoked:
            return refusal(401, 190)
        if url.startswith(UPLOAD):
            return self._upload(method, url.removeprefix(f"{UPLOAD}/"), kwargs)
        return self._graph(method, url.removeprefix(f"{GRAPH}/"), sign_in, kwargs)

    def _token(self, data: dict) -> requests.Response:
        assert (data["client_id"], data["client_secret"]) == ("app", "secret")
        return answer(200, {"access_token": "system-user-1", **self.grant})

    def _graph(
        self, method: str, path: str, sign_in: str, kwargs: dict
    ) -> requests.Response:
        if path.startswith("me/"):
            return self._me(method, path, sign_in)
        if path == f"{ACCOUNT}/media":
            return self._open(kwargs["data"])
        if path == f"{ACCOUNT}/media_publish":
            return self._publish(kwargs["data"]["creation_id"])
        if method == "DELETE":
            gone = self.media.pop(path, None)
            return answer(200, {"success": True}) if gone else _unknown_object()
        found = self._object(path)
        return answer(200, found) if found else _unknown_object()

    def _me(self, method: str, path: str, sign_in: str) -> requests.Response:
        if path == "me/assigned_instagram_accounts":
            return answer(200, {"data": self.accounts})
        assert path == "me/permissions", path
        if method == "DELETE":
            self.revoked.append(sign_in)
            return answer(200, {"success": True})
        rows = [{"permission": p, "status": "granted"} for p in self.granted]
        return answer(200, {"data": rows})

    def _object(self, path: str) -> dict | None:
        if path == ACCOUNT:
            return self.accounts[0] | ({"name": self.name} if self.name else {})
        if path in self.containers:
            return {"status_code": self.containers[path].status}
        return self.media.get(path)

    def _open(self, data: dict) -> requests.Response:
        assert (data["media_type"], data["upload_type"]) == ("REELS", "resumable")
        assert len(data["caption"]) <= 2200
        container_id = f"container-{len(self.containers) + 1}"
        self.containers[container_id] = Container(data["caption"], data["thumb_offset"])
        return answer(200, {"id": container_id, "uri": f"{UPLOAD}/{container_id}"})

    def _upload(self, method: str, container_id: str, kwargs: dict) -> Any:
        container = self.containers[container_id]
        if method == "GET":
            return answer(200, {"offset": len(container.received)})
        headers = kwargs["headers"]
        container.size = int(headers["file_size"])
        assert int(headers["offset"]) == len(container.received)
        assert len(kwargs["data"]) == container.size - len(container.received)
        # As http.client does: what arrived before a cut stays.
        while part := kwargs["data"].read(3):
            container.received += part
            self.after_a_part()
        container.status = self.becomes
        return answer(200, {"success": True})

    def _publish(self, container_id: str) -> requests.Response:
        """Again gives the same post, never a second one."""
        container = self.containers.get(container_id)
        if container is None:
            return refusal(400, 24, 2207008)
        assert container.status in ("FINISHED", "PUBLISHED"), container.status
        if container.media_id is None:
            container.media_id = f"media-{len(self.media) + 1}"
            container.status = "PUBLISHED"
            self.media[container.media_id] = {
                "id": container.media_id,
                "caption": container.caption,
                "permalink": f"https://www.instagram.com/reel/{container.media_id}/",
                "like_count": 0,
                "comments_count": 0,
                "insights": {"data": [{"name": "views", "values": [{"value": 0}]}]},
            }
        return answer(200, {"id": container.media_id})
