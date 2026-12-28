"""TikTok: Login Kit, then the Content Posting API's direct post with a file
upload (docs/BACKEND.md §5).

Until TikTok audits pushIt, at most 5 creators a day may post, only to a
private account, and each post is seen by its creator only. The API has no
delete, no edit and no numbers: the creator deletes a post in TikTok (delete
is assisted) and the post's page shows no numbers for TikTok.
"""

import datetime as dt
from dataclasses import asdict, dataclass
from http import HTTPStatus
from typing import Any
from urllib.parse import urlencode

import requests
from django.conf import settings
from django.core.cache import cache
from django.utils import timezone

from pushit.core.choices import Platform
from pushit.platforms.adapter import (
    Connection,
    Credentials,
    NotPermittedError,
    PlatformError,
    PublishRequest,
    RemotePost,
    RemoteStats,
    TikTokCreator,
    TikTokOptions,
)
from pushit.platforms.capabilities import PlatformCapability, capability_of
from pushit.platforms.choices import RemoteStatus, TargetFailureReason, TikTokPrivacy
from pushit.platforms.http import Http, VideoBody, is_outage, json_of, open_video, send
from pushit.platforms.limits import max_caption_length_for

_AUTHORIZE = "https://www.tiktok.com/v2/auth/authorize/"
_API = "https://open.tiktokapis.com/v2"
_TOKEN = f"{_API}/oauth/token/"
_REVOKE = f"{_API}/oauth/revoke/"
_CREATOR = "/post/publish/creator_info/query/"
_INIT = "/post/publish/video/init/"
_STATUS = "/post/publish/status/fetch/"
# Login Kit's own, and posting, which also reads what the creator may post.
_POSTING = "video.publish"
_SCOPES = ("user.info.basic", _POSTING)
_JSON = "application/json; charset=UTF-8"
# Bytes in each part of an upload: TikTok takes parts of 5 to 64 MB, and a
# last part of up to 128 MB, which takes the rest.
_PART = 10_000_000
# An attempt whose answer was lost finds its upload for this long.
_UPLOADS_KEPT = dt.timedelta(days=1)

_PRIVACY = {
    TikTokPrivacy.EVERYONE: "PUBLIC_TO_EVERYONE",
    TikTokPrivacy.FRIENDS: "MUTUAL_FOLLOW_FRIENDS",
    TikTokPrivacy.FOLLOWERS: "FOLLOWER_OF_CREATOR",
    TikTokPrivacy.ONLY_ME: "SELF_ONLY",
}
_PRIVACY_OF = {value: privacy for privacy, value in _PRIVACY.items()}
_COMPLETE = "PUBLISH_COMPLETE"
_FAILED = "FAILED"
_UPLOADING = "PROCESSING_UPLOAD"

# The API's error codes, as the creator reads them.
_SIGNED_OUT = {"access_token_invalid", "scope_not_authorized", "auth_removed"}
_REFUSALS = {
    "spam_risk_too_many_posts": (
        "TikTok says this account posted too many times today. Try again tomorrow."
    ),
    "spam_risk_user_banned_from_posting": "TikTok doesn't let this account post now.",
    "reached_active_user_cap": (
        "Until TikTok reviews pushIt, it posts for 5 accounts a day. "
        "Try again tomorrow."
    ),
    "unaudited_client_can_only_post_to_private_accounts": (
        "Until TikTok reviews pushIt, it posts only to private accounts: "
        "set the TikTok account to private."
    ),
    "privacy_level_option_mismatch": (
        "This TikTok account doesn't offer that privacy. Choose it again."
    ),
}


@dataclass(frozen=True)
class _Upload:
    publish_id: str
    username: str
    size: int


class TikTokAdapter:
    # Revoking ends the creator's approval of pushIt, so every token.
    revoking_ends_every_sign_in = True

    def __init__(self, http: Http = requests) -> None:
        self._http = http

    @property
    def capabilities(self) -> PlatformCapability:
        return capability_of(Platform.TIKTOK)

    def authorization_url(
        self, *, state: str, redirect_uri: str, code_challenge: str
    ) -> str:
        """TikTok sends the creator back only to a registered https page,
        never to localhost: the forwarding page (TIKTOK_REDIRECT_URI) passes
        the answer on to redirect_uri, this server's callback. A web app has
        no PKCE: the code is of no use without the app's secret."""
        del redirect_uri, code_challenge
        query = {
            "client_key": settings.TIKTOK_CLIENT_KEY,
            "scope": ",".join(_SCOPES),
            "response_type": "code",
            "redirect_uri": settings.TIKTOK_REDIRECT_URI,
            "state": state,
        }
        return f"{_AUTHORIZE}?{urlencode(query)}"

    def exchange_code(
        self, *, code: str, redirect_uri: str, code_verifier: str
    ) -> Connection:
        del redirect_uri, code_verifier
        tokens = self._token(
            TargetFailureReason.REJECTED_BY_PLATFORM,
            grant_type="authorization_code",
            code=code,
            redirect_uri=settings.TIKTOK_REDIRECT_URI,
        )
        credentials = _credentials(tokens)
        if _POSTING not in str(tokens.get("scope", "")).split(","):
            self.revoke(credentials)
            message = (
                "pushIt needs TikTok's permission to post videos. "
                "Connect again and leave it on."
            )
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        creator = self.creator(credentials)
        return Connection(
            handle=f"@{creator.username}",
            label=creator.nickname or creator.username,
            account_type="creator",
            credentials=credentials,
        )

    def refresh(self, credentials: Credentials) -> Credentials:
        """A new pair of tokens: TikTok may change the refresh token too."""
        tokens = self._token(
            TargetFailureReason.SIGN_IN_EXPIRED,
            grant_type="refresh_token",
            refresh_token=credentials.refresh_token or "",
        )
        return _credentials(tokens)

    def revoke(self, credentials: Credentials) -> None:
        """A token already ended is fine."""
        response = send(
            self._http,
            "POST",
            _REVOKE,
            data=_app() | {"token": credentials.access_token},
        )
        if is_outage(response):
            message = f"TikTok answered {response.status_code}."
            raise PlatformError(TargetFailureReason.NETWORK, message)

    def creator(self, credentials: Credentials) -> TikTokCreator:
        """What the account may post now. Until TikTok audits pushIt, its
        posts are seen by their creator only, whatever the account offers."""
        data = self._call(credentials, _CREATOR)
        seconds = data.get("max_video_post_duration_sec")
        offered = [
            _PRIVACY_OF[option]
            for option in data.get("privacy_level_options", [])
            if option in _PRIVACY_OF
        ]
        if not settings.TIKTOK_AUDITED:
            offered = [p for p in offered if p == TikTokPrivacy.ONLY_ME]
        username = str(data.get("creator_username", ""))
        return TikTokCreator(
            username=username,
            nickname=str(data.get("creator_nickname", "")) or username,
            privacy_options=tuple(offered),
            comments_off=bool(data.get("comment_disabled")),
            duet_off=bool(data.get("duet_disabled")),
            stitch_off=bool(data.get("stitch_disabled")),
            max_duration=(
                dt.timedelta(seconds=seconds)
                if isinstance(seconds, int) and seconds > 0
                else None
            ),
        )

    def publish(self, credentials: Credentials, request: PublishRequest) -> RemotePost:
        """Not idempotent: exists() finds what an earlier attempt sent. The
        creator's options are read again first, as TikTok asks."""
        if request.tiktok is None:
            message = "No privacy was chosen for TikTok."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        creator = self.creator(credentials)
        post_info = _post_info(request, request.tiktok, creator)
        with open_video(self._http, request.video_url) as video:
            size = int(video.headers["Content-Length"])
            part, parts = _parts(size)
            data = self._call(
                credentials,
                _INIT,
                {
                    "post_info": post_info,
                    "source_info": {
                        "source": "FILE_UPLOAD",
                        "video_size": size,
                        "chunk_size": part,
                        "total_chunk_count": parts,
                    },
                },
            )
            publish_id, upload_url = data.get("publish_id"), data.get("upload_url")
            if not isinstance(publish_id, str) or not isinstance(upload_url, str):
                message = "TikTok gave no upload link."
                raise PlatformError(TargetFailureReason.UNKNOWN, message)
            _keep(request.reference, _Upload(publish_id, creator.username, size))
            self._send(upload_url, video, size=size, part=part, parts=parts)
        return self.status(credentials, publish_id)

    def exists(
        self, credentials: Credentials, request: PublishRequest
    ) -> RemotePost | None:
        """An upload cut short, or a video TikTok refused, made nothing: the
        next attempt sends the video again."""
        upload = _kept(request.reference)
        if upload is None:
            return None
        data = self._call(credentials, _STATUS, {"publish_id": upload.publish_id})
        state = data.get("status")
        received = data.get("uploaded_bytes")
        cut_short = (
            state == _UPLOADING and isinstance(received, int) and received < upload.size
        )
        if state == _FAILED or cut_short:
            return None
        return _remote(upload.publish_id, data)

    def status(self, credentials: Credentials, post_id: str) -> RemotePost:
        data = self._call(credentials, _STATUS, {"publish_id": post_id})
        if data.get("status") == _FAILED:
            raise _failure(str(data.get("fail_reason", "")))
        return _remote(post_id, data)

    def edit(
        self,
        credentials: Credentials,
        post_id: str,
        *,
        title: str | None,
        caption: str | None,
    ) -> None:
        """Never asked for: the capabilities name no field to edit."""
        message = "TikTok's API can't edit a post."
        raise NotPermittedError(message)

    def delete(self, credentials: Credentials, post_id: str) -> None:
        """Never asked for: deleting on TikTok is assisted."""
        message = "TikTok's API can't delete a post: the creator deletes it in TikTok."
        raise NotPermittedError(message)

    def stats(self, credentials: Credentials, post_id: str) -> RemoteStats:
        message = "TikTok's API gives no numbers for a post pushIt made."
        raise NotPermittedError(message)

    def _token(self, refused: TargetFailureReason, **fields: str) -> dict[str, Any]:
        """Login Kit's token endpoint. An answer that holds an error is a
        refusal, whatever its status."""
        response = send(self._http, "POST", _TOKEN, data=_app() | fields)
        if is_outage(response):
            message = f"TikTok answered {response.status_code}."
            raise PlatformError(TargetFailureReason.NETWORK, message)
        tokens = json_of(response)
        if (
            response.status_code != HTTPStatus.OK
            or "error" in tokens
            or not isinstance(tokens.get("access_token"), str)
        ):
            name = tokens.get("error")
            message = f"TikTok refused the sign-in ({name or response.status_code})."
            raise PlatformError(refused, message)
        return tokens

    def _call(
        self, credentials: Credentials, path: str, body: dict | None = None
    ) -> dict[str, Any]:
        """The API's data; its error code, which can come with a 200, is a
        PlatformError."""
        sent: dict[str, Any] = {} if body is None else {"json": body}
        response = send(
            self._http,
            "POST",
            f"{_API}{path}",
            headers={
                "Authorization": f"Bearer {credentials.access_token}",
                "Content-Type": _JSON,
            },
            **sent,
        )
        answer = json_of(response)
        error = answer.get("error")
        code = error.get("code", "") if isinstance(error, dict) else ""
        if response.status_code == HTTPStatus.OK and code == "ok":
            data = answer.get("data")
            return data if isinstance(data, dict) else {}
        raise _refusal(str(code), response)

    def _send(
        self,
        upload_url: str,
        video: requests.Response,
        *,
        size: int,
        part: int,
        parts: int,
    ) -> None:
        """The video in parts, in order. The link is the key: no token."""
        for index in range(parts):
            first = index * part
            last = size - 1 if index == parts - 1 else first + part - 1
            length = last - first + 1
            response = send(
                self._http,
                "PUT",
                upload_url,
                data=VideoBody(video, length),
                headers={
                    "Content-Type": "video/mp4",
                    "Content-Length": str(length),
                    "Content-Range": f"bytes {first}-{last}/{size}",
                },
            )
            if is_outage(response):
                message = f"TikTok's upload answered {response.status_code}."
                raise PlatformError(TargetFailureReason.NETWORK, message)
            if response.status_code not in (
                HTTPStatus.CREATED,
                HTTPStatus.PARTIAL_CONTENT,
            ):
                message = f"TikTok's upload answered {response.status_code}."
                raise PlatformError(TargetFailureReason.UNKNOWN, message)


def _app() -> dict[str, str]:
    """The app's key and secret, which Login Kit's endpoints take as fields."""
    return {
        "client_key": settings.TIKTOK_CLIENT_KEY,
        "client_secret": settings.TIKTOK_CLIENT_SECRET,
    }


def _credentials(tokens: dict[str, Any]) -> Credentials:
    """The sign-in ends with its refresh token; the access token, in 2 hours,
    is renewed before a call."""
    now = timezone.now()

    def after(key: str) -> dt.datetime | None:
        seconds = tokens.get(key)
        return now + dt.timedelta(seconds=seconds) if isinstance(seconds, int) else None

    refresh = tokens.get("refresh_token")
    return Credentials(
        access_token=tokens["access_token"],
        refresh_token=refresh if isinstance(refresh, str) and refresh else None,
        expires_at=after("refresh_expires_in"),
        access_expires_at=after("expires_in"),
    )


def _post_info(
    request: PublishRequest, options: TikTokOptions, creator: TikTokCreator
) -> dict[str, Any]:
    """What TikTok's rules allow of the creator's choices: only a privacy
    the account offers, and what it turned off stays off."""
    if options.privacy not in creator.privacy_options:
        message = _REFUSALS["privacy_level_option_mismatch"]
        raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
    limit = creator.max_duration
    if request.duration is not None and limit and request.duration > limit:
        message = f"This TikTok account posts videos of up to {_length(limit)}."
        raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
    return {
        "title": _title_of(request.caption),
        "privacy_level": _PRIVACY[options.privacy],
        "disable_comment": not options.allow_comments or creator.comments_off,
        "disable_duet": not options.allow_duet or creator.duet_off,
        "disable_stitch": not options.allow_stitch or creator.stitch_off,
        "video_cover_timestamp_ms": request.cover_at // dt.timedelta(milliseconds=1),
        "brand_organic_toggle": options.your_brand,
        "brand_content_toggle": options.branded_content,
    }


def _title_of(caption: str) -> str:
    """Cut to TikTok's limit, which counts UTF-16 code units: an emoji is two."""
    limit = 2 * max_caption_length_for(Platform.TIKTOK)
    units = caption.encode("utf-16-le")
    if len(units) <= limit:
        return caption
    return units[:limit].decode("utf-16-le", errors="ignore")


def _length(limit: dt.timedelta) -> str:
    seconds = int(limit.total_seconds())
    return f"{seconds // 60} min" if seconds % 60 == 0 else f"{seconds} s"


def _parts(size: int) -> tuple[int, int]:
    """TikTok's rule: parts of one size, the last taking the rest; a video
    smaller than a part goes whole."""
    if size <= _PART:
        return size, 1
    return _PART, size // _PART


def _remote(publish_id: str, data: dict[str, Any]) -> RemotePost:
    if data.get("status") != _COMPLETE:
        return RemotePost(publish_id, RemoteStatus.PROCESSING)
    ids = data.get("publicaly_available_post_id") or []
    username = cache.get(_username_key(publish_id))
    url = (
        f"https://www.tiktok.com/@{username}/video/{ids[0]}"
        if ids and username
        else None
    )
    return RemotePost(publish_id, RemoteStatus.PUBLISHED, url)


def _failure(reason: str) -> PlatformError:
    if reason == "auth_removed":
        message = "The creator removed pushIt's access in TikTok."
        return PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)
    if reason == "internal":
        message = "TikTok failed to process the video."
        return PlatformError(TargetFailureReason.UNKNOWN, message)
    message = _REFUSALS.get(reason, f"TikTok refused the video ({reason}).")
    return PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)


def _refusal(code: str, response: requests.Response) -> PlatformError:
    status = response.status_code
    if code == "rate_limit_exceeded" or is_outage(response):
        message = f"TikTok asks to wait ({code or status})."
        return PlatformError(TargetFailureReason.NETWORK, message)
    if code in _SIGNED_OUT or status == HTTPStatus.UNAUTHORIZED:
        message = f"TikTok ended the sign-in ({code or status})."
        return PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)
    if code in _REFUSALS:
        return PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, _REFUSALS[code])
    if code == "invalid_publish_id":
        message = "TikTok no longer knows this upload."
        return PlatformError(TargetFailureReason.UNKNOWN, message)
    if not code or code == "internal_error":
        message = f"TikTok answered {status}."
        return PlatformError(TargetFailureReason.UNKNOWN, message)
    message = f"TikTok refused the call ({code})."
    return PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)


def _upload_key(reference: str) -> str:
    return f"tiktok:upload:{reference}"


def _username_key(publish_id: str) -> str:
    return f"tiktok:username:{publish_id}"


def _keep(reference: str, upload: _Upload) -> None:
    seconds = _UPLOADS_KEPT.total_seconds()
    cache.set(_upload_key(reference), asdict(upload), seconds)
    cache.set(_username_key(upload.publish_id), upload.username, seconds)


def _kept(reference: str) -> _Upload | None:
    kept = cache.get(_upload_key(reference))
    return _Upload(**kept) if kept else None
