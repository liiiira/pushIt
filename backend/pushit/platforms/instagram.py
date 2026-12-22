"""Instagram reels, through the Instagram API with Unified login.

https://developers.facebook.com/documentation/instagram-platform/content-publishing

A reel is made in two steps: a container, that nobody sees, takes the video;
once Meta has prepared it, it is published. Seen on the real Instagram on 15
December 2026, where Meta's pages say nothing: an upload cut short goes on from
the byte the upload host names, and a container published twice gives the same
post twice.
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
from pushit.platforms import meta_graph
from pushit.platforms.adapter import (
    Connection,
    Credentials,
    NotPermittedError,
    PlatformError,
    PublishRequest,
    RemotePost,
    RemoteStats,
)
from pushit.platforms.capabilities import PlatformCapability, capability_of
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.http import Http, VideoBody, json_of, open_video, send
from pushit.platforms.meta_graph import MetaApp, refusal

logger = logging.getLogger(__name__)

# Without these a sign-in could never publish.
_NEEDED = ("instagram_basic", "instagram_content_publish")

# https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media
_MAX_CAPTION = 2200

# A post still in its container is known by the container's id, so marked.
_CONTAINER = "container:"
# Meta forgets a container after a day.
_CONTAINERS_KEPT = dt.timedelta(days=1)
# A publication takes some ten seconds.
_PUBLISHING_LASTS = dt.timedelta(minutes=2)

# status_code of a container.
_PREPARING = "IN_PROGRESS"
_READY = "FINISHED"
_PUBLISHED = "PUBLISHED"


@dataclass(frozen=True)
class _Container:
    """Kept in the cache by the post's reference, for the next attempt."""

    id: str
    upload_url: str
    size: int
    # What it was opened with, and keeps.
    caption: str
    cover_at_ms: int


class InstagramAdapter:
    # DELETE /me/permissions is for the creator's whole agreement with pushIt.
    revoking_ends_every_sign_in = True

    def __init__(self, *, http: Http = requests) -> None:
        self._http = http

    @property
    def capabilities(self) -> PlatformCapability:
        return capability_of(Platform.INSTAGRAM)

    def authorization_url(
        self, *, state: str, redirect_uri: str, code_challenge: str
    ) -> str:
        """Unified login has no PKCE: the code is of no use without the app's
        secret."""
        del code_challenge
        return meta_graph.authorization_url(
            _app(), state=state, redirect_uri=redirect_uri
        )

    def exchange_code(
        self, *, code: str, redirect_uri: str, code_verifier: str
    ) -> Connection:
        del code_verifier
        credentials = meta_graph.exchange_code(
            self._http, _app(), code=code, redirect_uri=redirect_uri
        )
        token = credentials.access_token
        self._require_permissions(token)
        accounts = self._accounts(token)
        if len(accounts) != 1:
            # Several: a post on the wrong one would be public.
            message = f"The creator approved {len(accounts)} accounts, not one."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        account = self._ask("GET", accounts[0]["id"], token, fields="username,name")
        username = account["username"]
        return Connection(
            handle=f"@{username}",
            label=account.get("name") or username,
            account_type="creator",
            credentials=credentials,
        )

    def refresh(self, credentials: Credentials) -> Credentials:
        """Nothing to renew with: a sign-in that ends is made again."""
        return credentials

    def access_ends_soon(self, credentials: Credentials) -> bool:
        """The token is the sign-in: it lasts as long."""
        return False

    def revoke(self, credentials: Credentials) -> None:
        meta_graph.revoke(self._http, credentials.access_token)

    def publish(self, credentials: Credentials, request: PublishRequest) -> RemotePost:
        """Streams the video from our storage into a container, then publishes
        it if Meta is ready. A later attempt goes on with the same container."""
        token = credentials.access_token
        account_id = self._account_id(token)
        container = _kept_container(request.reference)
        received = self._received(container, request, token) if container else None
        if container is None or received is None:
            container, received = None, 0
        if container is None or received < container.size:
            with open_video(self._http, request.video_url, received) as video:
                if container is None:
                    container = self._open_container(token, account_id, request, video)
                self._send(container, video, received, token)
        return self.status(credentials, f"{_CONTAINER}{container.id}")

    def exists(
        self, credentials: Credentials, request: PublishRequest
    ) -> RemotePost | None:
        """A container with the whole video counts: status() publishes it."""
        container = _kept_container(request.reference)
        if container is None:
            return None
        received = self._received(container, request, credentials.access_token)
        if received != container.size:
            return None
        return RemotePost(f"{_CONTAINER}{container.id}", RemoteStatus.PROCESSING)

    def status(self, credentials: Credentials, post_id: str) -> RemotePost:
        """Publishes a container that is ready; publishing it again, after an
        answer that was lost, gives the same post."""
        token = credentials.access_token
        if not post_id.startswith(_CONTAINER):
            return self._post(token, post_id)
        container_id = post_id.removeprefix(_CONTAINER)
        state = self._state(container_id, token)
        if _is_dropped(container_id) or state not in (_PREPARING, _READY, _PUBLISHED):
            return RemotePost(post_id, RemoteStatus.REMOVED)
        publishing = f"instagram:publishing:{container_id}"
        if state == _PREPARING or not cache.add(
            publishing, value=True, timeout=_PUBLISHING_LASTS.total_seconds()
        ):
            return RemotePost(post_id, RemoteStatus.PROCESSING)
        try:
            media_id = self._publish(token, container_id)
        finally:
            cache.delete(publishing)
        if _is_dropped(container_id):
            self.delete(credentials, media_id)
            return RemotePost(post_id, RemoteStatus.REMOVED)
        return self._post(token, media_id)

    def edit(
        self,
        credentials: Credentials,
        post_id: str,
        *,
        title: str | None,
        caption: str | None,
    ) -> None:
        """Never asked for: the capabilities name no field to edit."""
        message = "Instagram edits no published post."
        raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)

    def delete(self, credentials: Credentials, post_id: str) -> None:
        """A container is only never published: Meta forgets it by itself. One
        being published right now is taken down by status(), that sees the
        mark left here."""
        token = credentials.access_token
        if post_id.startswith(_CONTAINER):
            container_id = post_id.removeprefix(_CONTAINER)
            _drop(container_id)
            if self._state(container_id, token) != _PUBLISHED:
                return
            post_id = self._publish(token, container_id)
        response = meta_graph.call(self._http, "DELETE", post_id, token)
        if response.status_code == HTTPStatus.OK:
            return
        if meta_graph.is_not_permitted(response):
            # instagram_manage_contents, that a login configuration may lack.
            message = "The sign-in may not delete posts."
            raise NotPermittedError(message)
        if not meta_graph.is_no_such_object(response):
            raise refusal(response)
        self._account_id(token)  # Gone, unless it is the account that is.

    def stats(self, credentials: Credentials, post_id: str) -> RemoteStats:
        post = self._ask(
            "GET",
            post_id,
            credentials.access_token,
            fields="like_count,comments_count,insights.metric(views)",
        )
        insights = post.get("insights", {}).get("data", [])
        views = {row["name"]: row["values"][0]["value"] for row in insights}
        return RemoteStats(
            views=views.get("views", 0),
            likes=post.get("like_count", 0),
            comments=post.get("comments_count", 0),
        )

    def _require_permissions(self, token: str) -> None:
        rows = self._ask("GET", "me/permissions", token).get("data", [])
        granted = {row["permission"] for row in rows if row["status"] == "granted"}
        if missing := [needed for needed in _NEEDED if needed not in granted]:
            message = f"The sign-in lacks {', '.join(missing)}."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)

    def _accounts(self, token: str) -> list[dict[str, Any]]:
        answer = self._ask(
            "GET", "me/assigned_instagram_accounts", token, fields="id,username"
        )
        return answer.get("data", [])

    def _account_id(self, token: str) -> str:
        """The account the creator connected, while pushIt may still use it."""
        accounts = self._accounts(token)
        if not accounts:
            message = "pushIt lost its access to the Instagram account."
            raise PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)
        if len(accounts) > 1:
            message = "pushIt has several Instagram accounts to choose from."
            raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
        return accounts[0]["id"]

    def _open_container(
        self,
        token: str,
        account_id: str,
        request: PublishRequest,
        video: requests.Response,
    ) -> _Container:
        """Kept before the first byte leaves, so a later attempt finds it."""
        caption, cover_at_ms = _content(request)
        answer = self._ask(
            "POST",
            f"{account_id}/media",
            token,
            media_type="REELS",
            upload_type="resumable",
            caption=caption,
            thumb_offset=str(cover_at_ms),
        )
        if not answer.get("id") or not answer.get("uri"):
            message = "Meta gave no container to upload to."
            raise PlatformError(TargetFailureReason.UNKNOWN, message)
        container = _Container(
            id=answer["id"],
            upload_url=answer["uri"],
            size=int(video.headers["Content-Length"]),
            caption=caption,
            cover_at_ms=cover_at_ms,
        )
        cache.set(
            _container_key(request.reference),
            asdict(container),
            timeout=_CONTAINERS_KEPT.total_seconds(),
        )
        return container

    def _send(
        self, container: _Container, video: requests.Response, sent: int, token: str
    ) -> None:
        """`video` starts after the `sent` bytes Meta has already."""
        response = send(
            self._http,
            "POST",
            container.upload_url,
            headers={
                "Authorization": f"OAuth {token}",
                "offset": str(sent),
                "file_size": str(container.size),
            },
            data=VideoBody(video),
        )
        if response.status_code != HTTPStatus.OK:
            raise refusal(response)

    def _received(
        self, container: _Container, request: PublishRequest, token: str
    ) -> int | None:
        """How many bytes of the video Meta has; None when this container
        can't become the post. One that is the post already always can: what
        was edited since is too late for it."""
        state = self._state(container.id, token)
        if state == _PUBLISHED:
            return container.size
        if (container.caption, container.cover_at_ms) != _content(request):
            return None
        if state != _PREPARING:
            return container.size if state == _READY else None
        response = send(
            self._http,
            "GET",
            container.upload_url,
            headers={"Authorization": f"OAuth {token}"},
        )
        if response.status_code != HTTPStatus.OK:
            raise refusal(response)
        return int(json_of(response).get("offset", 0))

    def _state(self, container_id: str, token: str) -> str | None:
        """None for a container Meta no longer has."""
        found = self._object(container_id, token, fields="status_code,status")
        if found is None:
            return None
        state = found.get("status_code")
        if state not in (_PREPARING, _READY, _PUBLISHED):
            # `status` says why: "Error: ... error code 2207026".
            logger.warning("Instagram gave up a container: %s", found.get("status"))
        return state

    def _publish(self, token: str, container_id: str) -> str:
        path = f"{self._account_id(token)}/media_publish"
        media_id = self._ask("POST", path, token, creation_id=container_id).get("id")
        if not media_id:
            message = "Meta's answer has no post id."
            raise PlatformError(TargetFailureReason.UNKNOWN, message)
        return media_id

    def _post(self, token: str, media_id: str) -> RemotePost:
        found = self._object(media_id, token, fields="permalink")
        if found is None:
            self._account_id(token)  # Gone, unless it is the account that is.
            return RemotePost(media_id, RemoteStatus.REMOVED)
        return RemotePost(media_id, RemoteStatus.PUBLISHED, found.get("permalink"))

    def _object(self, object_id: str, token: str, *, fields: str) -> dict | None:
        response = meta_graph.call(
            self._http, "GET", object_id, token, params={"fields": fields}
        )
        if response.status_code == HTTPStatus.OK:
            return json_of(response)
        if meta_graph.is_no_such_object(response):
            return None
        raise refusal(response)

    def _ask(self, method: str, path: str, token: str, **fields: str) -> dict:
        sent = {"params" if method == "GET" else "data": fields}
        return meta_graph.ask(self._http, method, path, token, **sent)


def _app() -> MetaApp:
    return MetaApp(
        settings.META_APP_ID, settings.META_APP_SECRET, settings.META_LOGIN_CONFIG_ID
    )


def _content(request: PublishRequest) -> tuple[str, int]:
    cover_at_ms = request.cover_at // dt.timedelta(milliseconds=1)
    return request.caption[:_MAX_CAPTION], cover_at_ms


def _container_key(reference: str) -> str:
    return f"instagram:container:{reference}"


def _kept_container(reference: str) -> _Container | None:
    kept = cache.get(_container_key(reference))
    return _Container(**kept) if kept else None


def _dropped_key(container_id: str) -> str:
    return f"instagram:dropped:{container_id}"


def _drop(container_id: str) -> None:
    """The creator deleted the post: it must not go live any more."""
    cache.set(
        _dropped_key(container_id),
        value=True,
        timeout=_CONTAINERS_KEPT.total_seconds(),
    )


def _is_dropped(container_id: str) -> bool:
    return bool(cache.get(_dropped_key(container_id)))
