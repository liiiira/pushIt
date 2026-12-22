"""Bluesky, through the AT Protocol, with an app password.

https://docs.bsky.app/docs/advanced-guides/posts
https://docs.bsky.app/docs/tutorials/video
Lexicons: github.com/bluesky-social/atproto, packages/api/lexicons.

Bluesky has no consent page for a server like pushIt's without a public
https:// address, so the creator types their handle and an app password on
pushIt's own page, next to the callback. pushIt keeps the session Bluesky
gives back, never the password: an access token that lasts 2 hours and a
refresh token that lasts 90 days, a new pair at each refresh.

A post with a video is made in two steps: Bluesky's video service takes the
video and prepares it, then the post is made with it. Its record key is chosen
before, so a post made twice is one post. Seen on the real Bluesky on 22
December 2026: a post can be edited for five minutes after it is made, in
beta, which is too soon for pushIt's edits; and there are no view counts.
"""

import base64
import binascii
import datetime as dt
import json
import logging
import re
import secrets
import time
from dataclasses import asdict, dataclass
from http import HTTPStatus
from typing import Any
from urllib.parse import urlencode

import requests
from django.core.cache import cache
from django.utils import timezone

from pushit.core.choices import Platform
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
from pushit.platforms.http import Http, VideoBody, is_outage, json_of, open_video, send

logger = logging.getLogger(__name__)

# Public reads: handles, profiles, posts and their numbers.
_APPVIEW = "https://public.api.bsky.app/xrpc"
_PLC = "https://plc.directory"
_VIDEO = "https://video.bsky.app/xrpc"
_POST = "app.bsky.feed.post"

# Sessions an app password opens. The account's own password opens
# com.atproto.access, which could change the account itself.
_APP_PASSWORD_SCOPES = ("com.atproto.appPass", "com.atproto.appPassPrivileged")
# Refused or ended tokens, as XRPC names them.
_SIGNED_OUT = ("ExpiredToken", "InvalidToken", "AuthenticationRequired")

# An access token about to end is renewed before a call, which takes minutes
# at most: the upload of a large video.
_ACCESS_MARGIN = dt.timedelta(minutes=15)
# The upload's own token, for the video service.
_SERVICE_TOKEN_LASTS = dt.timedelta(minutes=30)
# Between pushIt's page and the app finishing the connection.
_SIGN_IN_KEPT = dt.timedelta(minutes=10)
_PDS_KEPT = dt.timedelta(days=1)
_UPLOADS_KEPT = dt.timedelta(days=1)
_POSTING_LASTS = dt.timedelta(minutes=1)

# The text's limit is 300 graphemes. Each grapheme is one character or more,
# so 300 characters are always within it.
_MAX_TEXT = 300
_COMPLETED = "JOB_STATE_COMPLETED"
_FAILED = "JOB_STATE_FAILED"
# A hashtag's limit; one longer is left as text.
_MAX_TAG = 64
_TID_ALPHABET = "234567abcdefghijklmnopqrstuvwxyz"

_URL = re.compile(r"https?://[^\s]+")
_TAG = re.compile(r"(?:^|(?<=\s))#([^\s#]+)")
_TRAILING = ".,;:!?)]}\"'"


@dataclass(frozen=True)
class _Upload:
    """A post being made, kept in the cache by the post's reference and by
    its id: its video, once sent, and what it is made with."""

    post_id: str
    text: str
    width: int | None
    height: int | None
    job_id: str | None = None


class BlueskyAdapter:
    # deleteSession ends this session only: the app password goes on.
    revoking_ends_every_sign_in = False

    def __init__(self, *, http: Http = requests) -> None:
        self._http = http

    @property
    def capabilities(self) -> PlatformCapability:
        return capability_of(Platform.BLUESKY)

    def authorization_url(
        self, *, state: str, redirect_uri: str, code_challenge: str
    ) -> str:
        """pushIt's page, next to the callback, asks for the app password."""
        del code_challenge
        page = redirect_uri.removesuffix("/callback") + "/sign-in"
        return f"{page}?{urlencode({'state': state})}"

    def sign_in(self, *, identifier: str, password: str) -> str:
        """Signs in with an app password; returns a code for exchange_code,
        which takes it once. The password is used here and never kept."""
        handle = identifier.strip().removeprefix("@").lower()
        did = self._did_of(handle)
        pds = self._pds_of(did)
        response = send(
            self._http,
            "POST",
            f"{pds}/com.atproto.server.createSession",
            json={"identifier": did, "password": password},
        )
        if response.status_code == HTTPStatus.UNAUTHORIZED:
            message = "Bluesky refused this handle and password."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        session = _answer(response)
        access, refresh = session["accessJwt"], session["refreshJwt"]
        if _claims(access).get("scope") not in _APP_PASSWORD_SCOPES:
            try:
                self.revoke(Credentials(access, refresh, None))
            except PlatformError as error:
                logger.warning("A full session stays open on Bluesky: %s", error)
            message = (
                "This is the account's own password: pushIt takes an app password."
            )
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        code = secrets.token_urlsafe(32)
        signed_in = {
            "access": access,
            "refresh": refresh,
            "handle": session.get("handle") or handle,
            "label": self._display_name(did) or session.get("handle") or handle,
        }
        cache.set(_sign_in_key(code), signed_in, _SIGN_IN_KEPT.total_seconds())
        return code

    def exchange_code(
        self, *, code: str, redirect_uri: str, code_verifier: str
    ) -> Connection:
        del redirect_uri, code_verifier
        key = _sign_in_key(code)
        signed_in = cache.get(key)
        if signed_in is None or not cache.delete(key):
            message = "This sign-in expired."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        return Connection(
            handle=f"@{signed_in['handle']}",
            label=signed_in["label"],
            account_type="creator",
            credentials=_credentials(signed_in["access"], signed_in["refresh"]),
        )

    def refresh(self, credentials: Credentials) -> Credentials:
        """A new pair of tokens; Bluesky takes each refresh token once."""
        session = self._session_call("com.atproto.server.refreshSession", credentials)
        return _credentials(session["accessJwt"], session["refreshJwt"])

    def revoke(self, credentials: Credentials) -> None:
        """Ends this session. One already ended is fine."""
        try:
            self._session_call("com.atproto.server.deleteSession", credentials)
        except PlatformError as error:
            if error.reason != TargetFailureReason.SIGN_IN_EXPIRED:
                raise

    def access_ends_soon(self, credentials: Credentials) -> bool:
        """The access token lasts 2 hours, the sign-in 90 days: renewed
        before a call that might outlast it."""
        ends = _claims(credentials.access_token).get("exp")
        if not isinstance(ends, int):
            return True
        return dt.datetime.fromtimestamp(ends, dt.UTC) < timezone.now() + _ACCESS_MARGIN

    def publish(self, credentials: Credentials, request: PublishRequest) -> RemotePost:
        """Sends the video to the video service, unless an earlier attempt
        did, then makes the post if the video is ready. Its text is the one
        asked for last: it is only used once the video is ready."""
        did = _did_in(credentials)
        kept = _kept_upload(request.reference)
        if kept is not None and self._has_record(kept.post_id):
            return self._published(kept.post_id)
        upload = _Upload(
            post_id=kept.post_id if kept else f"at://{did}/{_POST}/{_tid()}",
            text=_text_of(request.caption),
            width=request.width,
            height=request.height,
            job_id=kept.job_id if kept else None,
        )
        _keep(request.reference, upload)
        if upload.job_id is None:
            upload = _Upload(
                **asdict(upload) | {"job_id": self._send(credentials, did, request)}
            )
            _keep(request.reference, upload)
        return self.status(credentials, upload.post_id)

    def exists(
        self, credentials: Credentials, request: PublishRequest
    ) -> RemotePost | None:
        """A post being prepared counts: status() makes it."""
        upload = _kept_upload(request.reference)
        if upload is None:
            return None
        if self._has_record(upload.post_id):
            return self._published(upload.post_id)
        if upload.job_id is None:
            return None
        return RemotePost(upload.post_id, RemoteStatus.PROCESSING)

    def status(self, credentials: Credentials, post_id: str) -> RemotePost:
        """Makes the post once its video is ready. One deleted meanwhile, or
        forgotten, never goes up."""
        if self._has_record(post_id):
            return self._published(post_id)
        upload = _pending(post_id)
        if upload is None:
            return RemotePost(post_id, RemoteStatus.REMOVED)
        if upload.job_id is None:
            message = "The video never reached Bluesky."
            raise PlatformError(TargetFailureReason.UNKNOWN, message)
        job = self._job(upload.job_id)
        if job.get("state") == _FAILED:
            message = f"Bluesky could not prepare the video: {job.get('error', '')}"
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        posting = f"bluesky:posting:{post_id}"
        if job.get("state") != _COMPLETED or not job.get("blob"):
            return RemotePost(post_id, RemoteStatus.PROCESSING)
        if not cache.add(posting, value=True, timeout=_POSTING_LASTS.total_seconds()):
            return RemotePost(post_id, RemoteStatus.PROCESSING)
        try:
            self._create(credentials, upload, job["blob"])
        finally:
            cache.delete(posting)
        if _pending(post_id) is None:
            self.delete(credentials, post_id)
            return RemotePost(post_id, RemoteStatus.REMOVED)
        # Made: if the creator deletes it on Bluesky, it stays deleted.
        cache.delete(_pending_key(post_id))
        return self._published(post_id)

    def edit(
        self,
        credentials: Credentials,
        post_id: str,
        *,
        title: str | None,
        caption: str | None,
    ) -> None:
        """Never asked for: the capabilities name no field to edit."""
        message = "Bluesky edits a post only in the five minutes after it."
        raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)

    def delete(self, credentials: Credentials, post_id: str) -> None:
        """A post still being prepared is dropped: status() never makes it."""
        cache.delete(_pending_key(post_id))
        did, rkey = _parts(post_id)
        self._call(
            "POST",
            f"{self._pds_of(did)}/com.atproto.repo.deleteRecord",
            credentials.access_token,
            json={"repo": did, "collection": _POST, "rkey": rkey},
        )

    def stats(self, credentials: Credentials, post_id: str) -> RemoteStats:
        posts = self._public("app.bsky.feed.getPosts", uris=post_id).get("posts", [])
        post = posts[0] if posts else {}
        return RemoteStats(
            views=0,
            likes=post.get("likeCount", 0),
            comments=post.get("replyCount", 0),
        )

    def _did_of(self, handle: str) -> str:
        response = send(
            self._http,
            "GET",
            f"{_APPVIEW}/com.atproto.identity.resolveHandle",
            params={"handle": handle},
        )
        if response.status_code == HTTPStatus.BAD_REQUEST:
            message = "Bluesky has no such handle."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        return _answer(response)["did"]

    def _pds_of(self, did: str) -> str:
        """The creator's own server, from their DID document."""
        key = f"bluesky:pds:{did}"
        if (kept := cache.get(key)) is not None:
            return kept
        if did.startswith("did:plc:"):
            url = f"{_PLC}/{did}"
        elif did.startswith("did:web:"):
            url = f"https://{did.removeprefix('did:web:')}/.well-known/did.json"
        else:
            message = "Bluesky named an identity pushIt can't read."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        services = _answer(send(self._http, "GET", url)).get("service", [])
        endpoints = [
            service.get("serviceEndpoint")
            for service in services
            if service.get("id") in ("#atproto_pds", f"{did}#atproto_pds")
        ]
        if not endpoints or not isinstance(endpoints[0], str):
            message = "The account has no Bluesky server."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        pds = f"{endpoints[0].rstrip('/')}/xrpc"
        cache.set(key, pds, _PDS_KEPT.total_seconds())
        return pds

    def _display_name(self, did: str) -> str:
        """Only a label: an outage leaves the handle in its place."""
        try:
            return self._public("app.bsky.actor.getProfile", actor=did).get(
                "displayName", ""
            )
        except PlatformError:
            return ""

    def _send(self, credentials: Credentials, did: str, request: PublishRequest) -> str:
        """Streams the video from our storage to the video service; returns
        its job. Sent again, the same video is named by the job it has."""
        pds = self._pds_of(did)
        ends = int(time.time() + _SERVICE_TOKEN_LASTS.total_seconds())
        token = self._call(
            "GET",
            f"{pds}/com.atproto.server.getServiceAuth",
            credentials.access_token,
            params={
                "aud": f"did:web:{pds.removeprefix('https://').removesuffix('/xrpc')}",
                "lxm": "com.atproto.repo.uploadBlob",
                "exp": ends,
            },
        )["token"]
        with open_video(self._http, request.video_url) as video:
            response = send(
                self._http,
                "POST",
                f"{_VIDEO}/app.bsky.video.uploadVideo",
                params={"did": did, "name": f"{request.reference}.mp4"},
                headers={
                    "Authorization": f"Bearer {token}",
                    "Content-Type": "video/mp4",
                },
                data=VideoBody(video),
            )
        if is_outage(response):
            raise _refusal(response)
        job = json_of(response)
        if job.get("jobId"):
            return job["jobId"]
        message = f"Bluesky refused the video: {job.get('message') or job.get('error')}"
        raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)

    def _job(self, job_id: str) -> dict[str, Any]:
        response = send(
            self._http,
            "GET",
            f"{_VIDEO}/app.bsky.video.getJobStatus",
            params={"jobId": job_id},
        )
        return _answer(response).get("jobStatus", {})

    def _create(self, credentials: Credentials, upload: _Upload, blob: dict) -> None:
        """Bluesky refuses a second post with the same key: an answer that
        was lost is found by the record."""
        did, rkey = _parts(upload.post_id)
        embed: dict[str, Any] = {"$type": "app.bsky.embed.video", "video": blob}
        if upload.width and upload.height:
            embed["aspectRatio"] = {"width": upload.width, "height": upload.height}
        record: dict[str, Any] = {
            "$type": _POST,
            "text": upload.text,
            "createdAt": timezone.now()
            .isoformat(timespec="milliseconds")
            .replace("+00:00", "Z"),
            "embed": embed,
        }
        if facets := _facets(upload.text):
            record["facets"] = facets
        try:
            self._call(
                "POST",
                f"{self._pds_of(did)}/com.atproto.repo.createRecord",
                credentials.access_token,
                json={"repo": did, "collection": _POST, "rkey": rkey, "record": record},
            )
        except PlatformError:
            if not self._has_record(upload.post_id):
                raise

    def _has_record(self, post_id: str) -> bool:
        did, rkey = _parts(post_id)
        response = send(
            self._http,
            "GET",
            f"{self._pds_of(did)}/com.atproto.repo.getRecord",
            params={"repo": did, "collection": _POST, "rkey": rkey},
        )
        if json_of(response).get("error") == "RecordNotFound":
            return False
        _answer(response)
        return True

    def _published(self, post_id: str) -> RemotePost:
        did, rkey = _parts(post_id)
        url = f"https://bsky.app/profile/{did}/post/{rkey}"
        return RemotePost(post_id, RemoteStatus.PUBLISHED, url)

    def _session_call(self, nsid: str, credentials: Credentials) -> dict[str, Any]:
        """refreshSession and deleteSession take the refresh token."""
        token = credentials.refresh_token or ""
        did = _claims(token).get("sub")
        if not isinstance(did, str):
            message = "No refresh token."
            raise PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)
        return self._call("POST", f"{self._pds_of(did)}/{nsid}", token)

    def _call(self, method: str, url: str, token: str, **kwargs: Any) -> dict[str, Any]:
        headers = {"Authorization": f"Bearer {token}"}
        return _answer(send(self._http, method, url, headers=headers, **kwargs))

    def _public(self, nsid: str, **params: str) -> dict[str, Any]:
        return _answer(send(self._http, "GET", f"{_APPVIEW}/{nsid}", params=params))


def _answer(response: requests.Response) -> dict[str, Any]:
    if response.status_code != HTTPStatus.OK:
        raise _refusal(response)
    return json_of(response)


def _refusal(response: requests.Response) -> PlatformError:
    """Never quotes the answer's message: it may name the request."""
    name = json_of(response).get("error", "")
    message = f"Bluesky: {response.status_code} {name}".strip()
    if is_outage(response):
        return PlatformError(TargetFailureReason.NETWORK, message)
    if name in _SIGNED_OUT or response.status_code == HTTPStatus.UNAUTHORIZED:
        return PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)
    if (
        HTTPStatus.BAD_REQUEST
        <= response.status_code
        < HTTPStatus.INTERNAL_SERVER_ERROR
    ):
        return PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
    return PlatformError(TargetFailureReason.UNKNOWN, message)


def _claims(token: str) -> dict[str, Any]:
    """A JWT's claims, unchecked: Bluesky checks its own tokens."""
    try:
        payload = token.split(".")[1]
        claims = json.loads(
            base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4))
        )
    except (IndexError, ValueError, binascii.Error):
        return {}
    return claims if isinstance(claims, dict) else {}


def _credentials(access: str, refresh: str) -> Credentials:
    """The sign-in ends with its refresh token."""
    ends = _claims(refresh).get("exp")
    return Credentials(
        access_token=access,
        refresh_token=refresh,
        expires_at=dt.datetime.fromtimestamp(ends, dt.UTC)
        if isinstance(ends, int)
        else None,
    )


def _did_in(credentials: Credentials) -> str:
    did = _claims(credentials.access_token).get("sub")
    if not isinstance(did, str):
        message = "The sign-in names no Bluesky account."
        raise PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)
    return did


def _parts(post_id: str) -> tuple[str, str]:
    """The account and the record key of at://<did>/app.bsky.feed.post/<rkey>."""
    did, _, rkey = post_id.removeprefix("at://").partition(f"/{_POST}/")
    return did, rkey


def _tid() -> str:
    """A record key as Bluesky makes them: the time in microseconds, then a
    random clock id, in 13 sortable characters."""
    value = (time.time_ns() // 1000) << 10 | secrets.randbelow(1024)
    return "".join(_TID_ALPHABET[value >> shift & 31] for shift in range(60, -1, -5))


def _text_of(caption: str) -> str:
    return caption[:_MAX_TEXT]


def _facets(text: str) -> list[dict[str, Any]]:
    """Hashtags and links, which Bluesky marks by their place in the UTF-8
    bytes; the app shows them as such only then."""
    found: list[tuple[int, int, dict[str, str]]] = []
    for match in _URL.finditer(text):
        url = match.group().rstrip(_TRAILING)
        feature = {"$type": "app.bsky.richtext.facet#link", "uri": url}
        found.append((match.start(), match.start() + len(url), feature))
    for match in _TAG.finditer(text):
        tag = match.group(1).rstrip(_TRAILING)
        if not tag or tag.isdigit() or len(tag) > _MAX_TAG:
            continue
        feature = {"$type": "app.bsky.richtext.facet#tag", "tag": tag}
        found.append((match.start(), match.start(1) + len(tag), feature))
    return [
        {
            "index": {
                "byteStart": len(text[:start].encode()),
                "byteEnd": len(text[:end].encode()),
            },
            "features": [feature],
        }
        for start, end, feature in sorted(found, key=lambda item: item[0])
    ]


def _sign_in_key(code: str) -> str:
    return f"bluesky:sign-in:{code}"


def _upload_key(reference: str) -> str:
    return f"bluesky:upload:{reference}"


def _pending_key(post_id: str) -> str:
    return f"bluesky:pending:{post_id}"


def _keep(reference: str, upload: _Upload) -> None:
    for key in (_upload_key(reference), _pending_key(upload.post_id)):
        cache.set(key, asdict(upload), _UPLOADS_KEPT.total_seconds())


def _kept_upload(reference: str) -> _Upload | None:
    kept = cache.get(_upload_key(reference))
    return _Upload(**kept) if kept else None


def _pending(post_id: str) -> _Upload | None:
    kept = cache.get(_pending_key(post_id))
    return _Upload(**kept) if kept else None
