"""YouTube, through the YouTube Data API v3.

https://developers.google.com/youtube/v3/docs
"""

import datetime as dt
import logging
from dataclasses import asdict, dataclass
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
    RemoteStats,
)
from pushit.platforms.capabilities import PlatformCapability, capability_of
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.google_oauth import GoogleClient
from pushit.platforms.http import Http, is_outage, json_of, no_answer, send

logger = logging.getLogger(__name__)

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

# What videos.update may set in a snippet. It clears what it isn't sent.
_EDITABLE_SNIPPET = (
    "title",
    "description",
    "categoryId",
    "tags",
    "defaultLanguage",
    "defaultAudioLanguage",
)

# Error reasons that are not about the creator's video.
# https://developers.google.com/youtube/v3/docs/errors
_TRY_LATER = frozenset({"rateLimitExceeded", "userRateLimitExceeded"})
_OURS_TO_FIX = frozenset({"quotaExceeded", "dailyLimitExceeded", "accessNotConfigured"})


@dataclass(frozen=True)
class _Upload:
    """A resumable session: one video, however many attempts it takes. Kept in
    the cache by the post's reference."""

    url: str
    size: int
    # What the session was opened with.
    title: str
    description: str


@dataclass(frozen=True)
class _Progress:
    """What YouTube has of an upload: its first bytes, or the whole video."""

    received: int = 0
    video_id: str | None = None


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
        """Streams the video from our storage to YouTube. A later attempt goes
        on with the upload an earlier one opened: YouTube lists its video from
        then on, so a second upload would be a second video."""
        token = self._access_token(credentials)
        upload = _kept_upload(request.reference)
        progress = self._progress(upload, token) if upload else None
        if upload is None or progress is None:
            upload, progress = None, _Progress()
        video_id = progress.video_id
        if video_id is None:
            with self._open_video(request.video_url, progress.received) as video:
                if upload is None:
                    upload = self._start_upload(token, request, video)
                video_id = self._send(video, upload, progress.received, token)
        if upload and (upload.title, upload.description) != _text(request):
            self.edit(
                credentials, video_id, title=request.title, caption=request.caption
            )
        return RemotePost(video_id, RemoteStatus.PROCESSING)

    def exists(self, credentials: Credentials, reference: str) -> RemotePost | None:
        """Asks the upload session: one that finished gives the answer it gave
        then, however long ago. An unfinished one is no post yet: publish()
        goes on with it."""
        upload = _kept_upload(reference)
        if upload is None:
            return None
        progress = self._progress(upload, self._access_token(credentials))
        if progress is None or progress.video_id is None:
            return None
        return RemotePost(progress.video_id, RemoteStatus.PROCESSING)

    def status(self, credentials: Credentials, post_id: str) -> RemotePost:
        video = self._one(
            "videos", self._access_token(credentials), part="status", id=post_id
        )
        state = video["status"]["uploadStatus"] if video else "deleted"
        if state in _GIVEN_UP:
            return RemotePost(post_id, RemoteStatus.REMOVED)
        if state == "processed":
            url = f"https://www.youtube.com/shorts/{post_id}"
            return RemotePost(post_id, RemoteStatus.PUBLISHED, url)
        return RemotePost(post_id, RemoteStatus.PROCESSING)

    def edit(
        self,
        credentials: Credentials,
        post_id: str,
        *,
        title: str | None,
        caption: str | None,
    ) -> None:
        token = self._access_token(credentials)
        current = self._video(token, post_id, part="snippet")["snippet"]
        snippet = {key: current[key] for key in _EDITABLE_SNIPPET if key in current}
        if title is not None:
            snippet["title"] = _title(title)
        if caption is not None:
            snippet["description"] = _description(caption)
        response = send(
            self._http,
            "PUT",
            f"{_API}/videos",
            params={"part": "snippet"},
            headers=_bearer(token),
            json={"id": post_id, "snippet": snippet},
        )
        if not response.ok:
            raise _refusal(response)

    def delete(self, credentials: Credentials, post_id: str) -> None:
        response = send(
            self._http,
            "DELETE",
            f"{_API}/videos",
            params={"id": post_id},
            headers=_bearer(self._access_token(credentials)),
        )
        if not response.ok and response.status_code != HTTPStatus.NOT_FOUND:
            raise _refusal(response)

    def stats(self, credentials: Credentials, post_id: str) -> RemoteStats:
        """The counts come as text, and one the creator hides not at all."""
        token = self._access_token(credentials)
        counts = self._video(token, post_id, part="statistics")["statistics"]
        return RemoteStats(
            views=int(counts.get("viewCount", 0)),
            likes=int(counts.get("likeCount", 0)),
            comments=int(counts.get("commentCount", 0)),
        )

    def _progress(self, upload: _Upload, token: str) -> _Progress | None:
        """None when nothing can come of this upload any more."""
        response = self._put(upload.url, token, content_range=f"bytes */{upload.size}")
        if is_outage(response) or response.status_code == HTTPStatus.UNAUTHORIZED:
            raise _refusal(response)
        if response.status_code == _INCOMPLETE:
            received = _received(response)
            if received == upload.size:
                message = "YouTube has the whole video and is not done with it."
                raise PlatformError(TargetFailureReason.NETWORK, message)
            return _Progress(received)
        if not response.ok:
            logger.warning("YouTube dropped an upload: %s", response.status_code)
            return None
        video_id = _video_id(response)
        video = self._one("videos", token, part="status", id=video_id)
        if video is not None and video["status"]["uploadStatus"] in _GIVEN_UP:
            return None
        # One YouTube doesn't list (yet) counts too: never a second post.
        return _Progress(upload.size, video_id)

    def _open_video(self, url: str, start: int) -> requests.Response:
        """Our copy of the video, from the byte `start` on."""
        part = {"headers": {"Range": f"bytes={start}-"}} if start else {}
        response = send(self._http, "GET", url, stream=True, **part)
        if is_outage(response):
            message = f"The storage answered {response.status_code}."
            raise PlatformError(TargetFailureReason.NETWORK, message)
        expected = HTTPStatus.PARTIAL_CONTENT if start else HTTPStatus.OK
        if response.status_code != expected or "Content-Length" not in response.headers:
            message = f"No video in the storage ({response.status_code})."
            raise PlatformError(TargetFailureReason.UNKNOWN, message)
        return response

    def _start_upload(
        self, token: str, request: PublishRequest, video: requests.Response
    ) -> _Upload:
        """Kept before the first byte leaves, so a later attempt finds it."""
        size = int(video.headers["Content-Length"])
        title, description = _text(request)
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
                "snippet": {"title": title, "description": description},
                "status": {"privacyStatus": settings.YOUTUBE_PRIVACY},
            },
        )
        if response.status_code != HTTPStatus.OK:
            raise _refusal(response)
        if "Location" not in response.headers:
            message = "YouTube gave no address to upload to."
            raise PlatformError(TargetFailureReason.UNKNOWN, message)
        upload = _Upload(response.headers["Location"], size, title, description)
        cache.set(
            _upload_key(request.reference),
            asdict(upload),
            timeout=int(_UPLOADS_KEPT.total_seconds()),
        )
        return upload

    def _send(
        self, video: requests.Response, upload: _Upload, sent: int, token: str
    ) -> str:
        """The video's id, once YouTube has all of it. `video` starts after the
        `sent` bytes it has already."""
        try:
            for chunk in video.iter_content(_CHUNK):
                end = sent + len(chunk)
                response = self._put(
                    upload.url,
                    token,
                    content_range=f"bytes {sent}-{end - 1}/{upload.size}",
                    data=chunk,
                )
                sent = end
                if response.status_code != _INCOMPLETE:
                    if not response.ok:
                        raise _refusal(response)
                    return _video_id(response)
                if _received(response) != sent:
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

    def _video(self, token: str, video_id: str, *, part: str) -> dict[str, Any]:
        video = self._one("videos", token, part=part, id=video_id)
        if video is None:
            message = "YouTube no longer has this video."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        return video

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


def _upload_key(reference: str) -> str:
    return f"youtube:upload:{reference}"


def _kept_upload(reference: str) -> _Upload | None:
    kept = cache.get(_upload_key(reference))
    return _Upload(**kept) if kept else None


def _received(response: requests.Response) -> int:
    """How many bytes a "Resume Incomplete" says YouTube has."""
    kept = response.headers.get("Range")
    return int(kept.rpartition("-")[2]) + 1 if kept else 0


def _text(request: PublishRequest) -> tuple[str, str]:
    return _title(request.title), _description(request.caption)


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
    code = _error_reason(response)
    if is_outage(response) or code in _TRY_LATER:
        reason = TargetFailureReason.NETWORK
    elif code in _OURS_TO_FIX:
        logger.error("YouTube refused pushIt itself: %s", code)
        reason = TargetFailureReason.UNKNOWN
    elif response.status_code == HTTPStatus.UNAUTHORIZED:
        reason = TargetFailureReason.SIGN_IN_EXPIRED
    else:
        reason = TargetFailureReason.REJECTED_BY_PLATFORM
    return PlatformError(reason, f"YouTube: {response.status_code} {code}".rstrip())


def _error_reason(response: requests.Response) -> str:
    """YouTube's own word for it (quotaExceeded, videoNotFound…), or ""."""
    try:
        return json_of(response)["error"]["errors"][0]["reason"]
    except (KeyError, IndexError, TypeError):
        return ""
