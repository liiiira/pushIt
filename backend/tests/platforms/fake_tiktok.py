"""TikTok as the adapter sees it: Login Kit's token endpoints, the Content
Posting API's direct post with a file upload, and our storage, answering over
a fake HTTP client. It keeps state, so a test checks what is on TikTok, not
which calls were made.

Shapes follow TikTok's reference pages as read on 22 December 2026; error
codes and the HTTP statuses that come with them are the ones those pages name.
"""

import secrets
from dataclasses import dataclass, field
from typing import Any

import requests

from tests.platforms.fake_http import (
    VIDEO_URL,
    Failures,
    answer,
    query_of,
    stored_video,
)

API = "https://open.tiktokapis.com/v2"
TOKEN = f"{API}/oauth/token/"
REVOKE = f"{API}/oauth/revoke/"
CREATOR = f"{API}/post/publish/creator_info/query/"
INIT = f"{API}/post/publish/video/init/"
STATUS = f"{API}/post/publish/status/fetch/"
UPLOADS = "https://open-upload.tiktokapis.com/video/"
CLIENT_KEY = "awclientkey"
CLIENT_SECRET = "client-s3cret"
# The page TikTok sends the creator back to, which forwards to the server.
FORWARDER = "https://pages.example/pushit/tiktok/"
OPEN_ID = "723f24d7-e717-40f8-a2b6-cb8464cd23b4"
USERNAME = "lyes.makes"
NICKNAME = "Lyes makes"
# Seconds: access tokens last 2 hours, refresh tokens 180 days.
ACCESS_LASTS = 2 * 3600
REFRESH_LASTS = 180 * 86400
ALL_PRIVACY = [
    "PUBLIC_TO_EVERYONE",
    "MUTUAL_FOLLOW_FRIENDS",
    "FOLLOWER_OF_CREATOR",
    "SELF_ONLY",
]
JSON = "application/json; charset=UTF-8"


def oauth_error(status: int, name: str, description: str) -> requests.Response:
    body = {"error": name, "error_description": description, "log_id": "log"}
    return answer(status, body)


def api(data: dict[str, Any]) -> requests.Response:
    return answer(200, {"data": data, "error": {"code": "ok", "message": ""}})


def api_error(status: int, code: str, message: str = "") -> requests.Response:
    error = {"code": code, "message": message or code, "log_id": "log"}
    return answer(status, {"data": {}, "error": error})


@dataclass
class Publish:
    title: str
    privacy: str
    disabled: dict[str, bool]
    commercial: dict[str, bool]
    cover_ms: int
    size: int
    part: int
    parts: int
    received: bytes = b""
    status: str = "PROCESSING_UPLOAD"
    fail_reason: str = ""
    post_id: int | None = None


@dataclass
class FakeTikTok(Failures):
    video: bytes = b"0123456789"
    privacy_options: list[str] = field(default_factory=lambda: list(ALL_PRIVACY))
    comment_disabled: bool = False
    duet_disabled: bool = False
    stitch_disabled: bool = True
    max_duration_s: int | None = 600  # None: TikTok leaves it out
    nickname: str = NICKNAME
    # A code the creator-info call answers instead, such as
    # spam_risk_too_many_posts; it comes with HTTP 200.
    cannot_post: str = ""
    # Until TikTok audits pushIt, only a private account takes a post.
    account_is_private: bool = True
    audited: bool = False
    # What a post becomes once its video is in.
    becomes: str = "PUBLISH_COMPLETE"
    fail_reason: str = "duration_check_failed"
    granted: str = "user.info.basic,video.publish"
    codes: set[str] = field(default_factory=lambda: {"the-code"})
    access: set[str] = field(default_factory=set)
    refresh: set[str] = field(default_factory=set)
    publishes: dict[str, Publish] = field(default_factory=dict)

    def tokens(self) -> dict[str, Any]:
        access = f"act.{secrets.token_hex(6)}"
        refresh = f"rft.{secrets.token_hex(6)}"
        self.access.add(access)
        self.refresh.add(refresh)
        return {
            "access_token": access,
            "expires_in": ACCESS_LASTS,
            "open_id": OPEN_ID,
            "refresh_expires_in": REFRESH_LASTS,
            "refresh_token": refresh,
            "scope": self.granted,
            "token_type": "Bearer",
        }

    def complete(self) -> list[Publish]:
        """Every post whose whole video arrived."""
        return [p for p in self.publishes.values() if len(p.received) == p.size]

    def _answer(self, method: str, url: str, kwargs: dict) -> requests.Response:
        if url == VIDEO_URL:
            return stored_video(self.video, kwargs.get("headers", {}))
        if url.startswith(UPLOADS):
            return self._upload(method, url, kwargs)
        handlers = {
            TOKEN: self._token,
            REVOKE: self._revoke,
            CREATOR: self._creator,
            INIT: self._init,
            STATUS: self._status,
        }
        if url not in handlers:
            return answer(404, b"")
        assert method == "POST", f"{method} {url}"
        return handlers[url](kwargs)

    # Login Kit: form fields, the app's own key and secret.

    def _token(self, kwargs: dict) -> requests.Response:
        form = kwargs["data"]
        assert (form["client_key"], form["client_secret"]) == (
            CLIENT_KEY,
            CLIENT_SECRET,
        )
        if form["grant_type"] == "authorization_code":
            assert form["redirect_uri"] == FORWARDER, "the URI TikTok sent the code to"
            if form["code"] not in self.codes:
                return oauth_error(
                    400, "invalid_grant", "Authorization code is expired."
                )
            self.codes.discard(form["code"])
            return answer(200, self.tokens())
        assert form["grant_type"] == "refresh_token", form
        if form["refresh_token"] not in self.refresh:
            return oauth_error(400, "invalid_grant", "Refresh token is invalid.")
        self.refresh.discard(form["refresh_token"])
        return answer(200, self.tokens())

    def _revoke(self, kwargs: dict) -> requests.Response:
        form = kwargs["data"]
        assert (form["client_key"], form["client_secret"]) == (
            CLIENT_KEY,
            CLIENT_SECRET,
        )
        if form["token"] not in self.access:
            return oauth_error(
                400, "invalid_request", "The request parameters are malformed."
            )
        # It ends the creator's approval of pushIt: every token goes.
        self.access.clear()
        self.refresh.clear()
        return answer(200, {})

    # The Content Posting API: a bearer token, JSON both ways.

    def _creator(self, kwargs: dict) -> requests.Response:
        if (refused := self._signed_out(kwargs)) is not None:
            return refused
        if self.cannot_post:
            return api_error(200, self.cannot_post, "The creator can't post now.")
        info = {
            "creator_avatar_url": "https://example.com/avatar.jpeg",
            "creator_username": USERNAME,
            "creator_nickname": self.nickname,
            "privacy_level_options": self.privacy_options,
            "comment_disabled": self.comment_disabled,
            "duet_disabled": self.duet_disabled,
            "stitch_disabled": self.stitch_disabled,
        }
        if self.max_duration_s is not None:
            info["max_video_post_duration_sec"] = self.max_duration_s
        return api(info)

    def _init(self, kwargs: dict) -> requests.Response:
        if (refused := self._signed_out(kwargs)) is not None:
            return refused
        info = kwargs["json"]["post_info"]
        source = kwargs["json"]["source_info"]
        if info["privacy_level"] not in self.privacy_options:
            return api_error(400, "privacy_level_option_mismatch")
        if not self.audited and not self.account_is_private:
            return api_error(403, "unaudited_client_can_only_post_to_private_accounts")
        assert len(info["title"]) <= 2200, "TikTok refuses a longer title"
        assert source["source"] == "FILE_UPLOAD"
        size, part, parts = (
            source["video_size"],
            source["chunk_size"],
            source["total_chunk_count"],
        )
        assert size == len(self.video), "the video's real size"
        assert parts == max(1, size // part), "whole parts; the last takes the rest"
        assert parts == 1 or part <= size
        publish_id = f"v_pub_file~v2-1.{len(self.publishes) + 1}"
        self.publishes[publish_id] = Publish(
            title=info["title"],
            privacy=info["privacy_level"],
            disabled={k: info[k] for k in ("disable_comment", "disable_duet")}
            | {"disable_stitch": info["disable_stitch"]},
            commercial={
                k: info.get(k, False)
                for k in ("brand_content_toggle", "brand_organic_toggle")
            },
            cover_ms=info["video_cover_timestamp_ms"],
            size=size,
            part=part,
            parts=parts,
        )
        upload_url = f"{UPLOADS}?upload_id={len(self.publishes)}&upload_token=Xza123"
        return api({"publish_id": publish_id, "upload_url": upload_url})

    def _upload(self, method: str, url: str, kwargs: dict) -> requests.Response:
        assert method == "PUT"
        assert "Authorization" not in kwargs["headers"], "the link is the key"
        publish = list(self.publishes.values())[int(query_of(url)["upload_id"]) - 1]
        headers = kwargs["headers"]
        assert headers["Content-Type"] == "video/mp4"
        first, last = map(
            int,
            headers["Content-Range"].removeprefix("bytes ").split("/")[0].split("-"),
        )
        assert headers["Content-Range"].endswith(f"/{publish.size}")
        assert first == len(publish.received), "parts arrive in order"
        index = first // publish.part
        expected_last = (
            publish.size - 1 if index == publish.parts - 1 else first + publish.part - 1
        )
        assert last == expected_last, (first, last, expected_last)
        assert int(headers["Content-Length"]) == last - first + 1
        body = kwargs["data"]
        sent = b""
        while chunk := body.read(4):
            sent += chunk
            self.after_a_part()
        assert len(sent) == last - first + 1
        publish.received += sent
        if len(publish.received) < publish.size:
            return answer(206, b"")
        assert publish.received == self.video
        publish.status = self.becomes
        if self.becomes == "FAILED":
            publish.fail_reason = self.fail_reason
        elif self.becomes == "PUBLISH_COMPLETE" and publish.privacy != "SELF_ONLY":
            publish.post_id = 7_300_000_000_000_000_000 + len(self.publishes)
        return answer(201, b"")

    def _status(self, kwargs: dict) -> requests.Response:
        if (refused := self._signed_out(kwargs)) is not None:
            return refused
        publish = self.publishes.get(kwargs["json"]["publish_id"])
        if publish is None:
            return api_error(400, "invalid_publish_id")
        data: dict[str, Any] = {
            "status": publish.status,
            "publicaly_available_post_id": [publish.post_id] if publish.post_id else [],
            "uploaded_bytes": len(publish.received),
        }
        if publish.fail_reason:
            data["fail_reason"] = publish.fail_reason
        return api(data)

    def _signed_out(self, kwargs: dict) -> requests.Response | None:
        headers = kwargs.get("headers", {})
        assert headers.get("Content-Type") == JSON, headers
        if headers.get("Authorization", "").removeprefix("Bearer ") not in self.access:
            return api_error(401, "access_token_invalid", "The token is invalid.")
        return None
