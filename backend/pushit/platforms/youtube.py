"""YouTube, through the YouTube Data API v3.

https://developers.google.com/youtube/v3/docs
"""

import datetime as dt
from http import HTTPStatus
from typing import Any

import requests
from django.conf import settings
from django.core.cache import cache

from pushit.core.choices import Platform
from pushit.platforms import google_oauth
from pushit.platforms.adapter import (
    Connection,
    Credentials,
    PlatformError,
    PublishRequest,
    RemotePost,
)
from pushit.platforms.capabilities import PlatformCapability, capability_of
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.google_oauth import GoogleClient
from pushit.platforms.http import Http, is_outage, json_of, no_answer, send

# Uploads, edits, deletes and reads; `youtube.upload` alone only uploads.
_SCOPE = "https://www.googleapis.com/auth/youtube"
_API = "https://youtube.googleapis.com/youtube/v3"
_UPLOAD = "https://youtube.googleapis.com/upload/youtube/v3/videos"

# What one request carries; YouTube asks for a multiple of 256 KiB.
# https://developers.google.com/youtube/v3/guides/using_resumable_upload_protocol
_CHUNK = 8 * 1024 * 1024
# YouTube's "Resume Incomplete": send the rest.
_INCOMPLETE = HTTPStatus.PERMANENT_REDIRECT
# Longer than YouTube keeps an upload session, which it doesn't say exactly.
_UPLOADS_KEPT = dt.timedelta(days=7)

# snippet.title and snippet.description: their longest, and the two signs
# neither takes. https://developers.google.com/youtube/v3/docs/videos
_MAX_TITLE = 100
_MAX_DESCRIPTION = 5000
_REFUSED_SIGNS = str.maketrans("<>", "\u2039\u203a")  # ones that look alike
# YouTube requires a title; pushIt doesn't.
_NO_TITLE = "Untitled"

# status.uploadStatus of a video that will never be watchable.
_GIVEN_UP = frozenset({"failed", "rejected", "deleted"})


class YoutubeAdapter:
    # Google's words: "Revocation removes all OAuth 2.0 scopes previously
    # granted to a project, invalidating any issued access or refresh tokens".
    revoking_ends_every_sign_in = True

    def __init__(self, *, http: Http = requests) -> None:
        self._http = http

    @property
    def capabilities(self) -> PlatformCapability:
        return capability_of(Platform.YOUTUBE)

    def authorization_url(
        self, *, state: str, redirect_uri: str, code_challenge: str
    ) -> str:
        return google_oauth.authorization_url(
            _client(),
            scope=_SCOPE,
            state=state,
            redirect_uri=redirect_uri,
            code_challenge=code_challenge,
        )

    def exchange_code(
        self, *, code: str, redirect_uri: str, code_verifier: str
    ) -> Connection:
        credentials = google_oauth.exchange_code(
            self._http,
            _client(),
            scope=_SCOPE,
            code=code,
            redirect_uri=redirect_uri,
            code_verifier=code_verifier,
        )
        channel = self._one(
            "channels", credentials.access_token, part="snippet", mine="true"
        )
        if channel is None:
            message = "This Google account has no YouTube channel."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        snippet = channel["snippet"]
        return Connection(
            handle=snippet.get("customUrl", ""),
            label=snippet["title"],
            account_type="channel",
            credentials=credentials,
        )

    def refresh(self, credentials: Credentials) -> Credentials:
        """Proves the sign-in still works. It ends when it did before: Google
        doesn't move the end of a refresh token."""
        return Credentials(
            access_token=self._access_token(credentials),
            refresh_token=credentials.refresh_token,
            expires_at=credentials.expires_at,
        )

    def revoke(self, credentials: Credentials) -> None:
        google_oauth.revoke(self._http, credentials)

    def publish(self, credentials: Credentials, request: PublishRequest) -> RemotePost:
        """Streams the video from our storage to YouTube, in one resumable
        session. Its address is kept before the first byte leaves, so exists()
        can ask YouTube what became of it."""
        token = self._access_token(credentials)
        with self._open_video(request.video_url) as video:
            size = int(video.headers["Content-Length"])
            session = self._start_session(token, request, size)
            cache.set(
                _session_key(request.reference),
                {"url": session, "size": size},
                timeout=int(_UPLOADS_KEPT.total_seconds()),
            )
            video_id = self._send(video, session=session, size=size, token=token)
        return RemotePost(video_id, RemoteStatus.PROCESSING)

    def exists(self, credentials: Credentials, reference: str) -> RemotePost | None:
        """Asks the upload session: one that finished gives the answer it gave
        then, however long ago."""
        session = cache.get(_session_key(reference))
        if session is None:
            return None
        token = self._access_token(credentials)
        response = self._put(
            session["url"], token, content_range=f"bytes */{session['size']}"
        )
        if is_outage(response) or response.status_code == HTTPStatus.UNAUTHORIZED:
            raise _refusal(response)
        if not response.ok or response.status_code == _INCOMPLETE:
            return None
        video_id = _video_id(response)
        video = self._one("videos", token, part="status", id=video_id)
        if video is not None and video["status"]["uploadStatus"] in _GIVEN_UP:
            return None
        # One YouTube doesn't list (yet) counts too: never a second post.
        return RemotePost(video_id, RemoteStatus.PROCESSING)

    def _open_video(self, url: str) -> requests.Response:
        response = send(self._http, "GET", url, stream=True)
        if is_outage(response):
            message = f"The storage answered {response.status_code}."
            raise PlatformError(TargetFailureReason.NETWORK, message)
        if (
            response.status_code != HTTPStatus.OK
            or "Content-Length" not in response.headers
        ):
            message = f"No video in the storage ({response.status_code})."
            raise PlatformError(TargetFailureReason.UNKNOWN, message)
        return response

    def _start_session(self, token: str, request: PublishRequest, size: int) -> str:
        response = send(
            self._http,
            "POST",
            _UPLOAD,
            params={"uploadType": "resumable", "part": "snippet,status"},
            headers={
                **_bearer(token),
                "X-Upload-Content-Length": str(size),
                "X-Upload-Content-Type": "video/*",
            },
            json={
                "snippet": {
                    "title": _title(request.title),
                    "description": _description(request.caption),
                },
                "status": {"privacyStatus": settings.YOUTUBE_PRIVACY},
            },
        )
        if response.status_code != HTTPStatus.OK:
            raise _refusal(response)
        if "Location" not in response.headers:
            message = "YouTube gave no address to upload to."
            raise PlatformError(TargetFailureReason.UNKNOWN, message)
        return response.headers["Location"]

    def _send(
        self, video: requests.Response, *, session: str, size: int, token: str
    ) -> str:
        """The video's id, once YouTube has all of it."""
        sent = 0
        try:
            for chunk in video.iter_content(_CHUNK):
                end = sent + len(chunk)
                response = self._put(
                    session,
                    token,
                    content_range=f"bytes {sent}-{end - 1}/{size}",
                    data=chunk,
                )
                sent = end
                if response.status_code != _INCOMPLETE:
                    if not response.ok:
                        raise _refusal(response)
                    return _video_id(response)
                if response.headers.get("Range") != f"bytes=0-{sent - 1}":
                    message = "YouTube kept only a part of what was sent."
                    raise PlatformError(TargetFailureReason.NETWORK, message)
        except requests.RequestException as error:
            raise no_answer(error) from None
        message = "The video ended before its size."
        raise PlatformError(TargetFailureReason.NETWORK, message)

    def _put(
        self, session: str, token: str, *, content_range: str, data: bytes = b""
    ) -> requests.Response:
        return send(
            self._http,
            "PUT",
            session,
            headers={**_bearer(token), "Content-Range": content_range},
            data=data,
            # 308 here means "send the rest", not a redirect.
            allow_redirects=False,
        )

    def _access_token(self, credentials: Credentials) -> str:
        return google_oauth.access_token(self._http, _client(), credentials)

    def _one(self, resource: str, token: str, **params: str) -> dict[str, Any] | None:
        """The one item a list call finds, or None."""
        response = send(
            self._http,
            "GET",
            f"{_API}/{resource}",
            params=params,
            headers=_bearer(token),
        )
        if response.status_code != HTTPStatus.OK:
            raise _refusal(response)
        return next(iter(json_of(response).get("items", [])), None)


def _client() -> GoogleClient:
    return GoogleClient(settings.YOUTUBE_CLIENT_ID, settings.YOUTUBE_CLIENT_SECRET)


def _session_key(reference: str) -> str:
    return f"youtube:upload:{reference}"


def _video_id(response: requests.Response) -> str:
    video_id = json_of(response).get("id")
    if not video_id:
        message = "YouTube's answer has no video id."
        raise PlatformError(TargetFailureReason.UNKNOWN, message)
    return video_id


def _title(title: str | None) -> str:
    fitting = (title or "").strip().translate(_REFUSED_SIGNS)[:_MAX_TITLE]
    return fitting or _NO_TITLE


def _description(caption: str) -> str:
    return caption.translate(_REFUSED_SIGNS)[:_MAX_DESCRIPTION]


def _bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _refusal(response: requests.Response) -> PlatformError:
    if is_outage(response):
        reason = TargetFailureReason.NETWORK
    else:
        reason = TargetFailureReason.REJECTED_BY_PLATFORM
    return PlatformError(reason, f"YouTube answered {response.status_code}.")
