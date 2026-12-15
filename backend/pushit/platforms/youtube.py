"""YouTube, through the YouTube Data API v3.

https://developers.google.com/youtube/v3/docs
"""

from http import HTTPStatus
from typing import Any

import requests
from django.conf import settings

from pushit.core.choices import Platform
from pushit.platforms import google_oauth
from pushit.platforms.adapter import Connection, Credentials, PlatformError
from pushit.platforms.capabilities import PlatformCapability, capability_of
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.google_oauth import GoogleClient
from pushit.platforms.http import Http, is_outage, json_of, send

# Uploads, edits, deletes and reads; `youtube.upload` alone only uploads.
_SCOPE = "https://www.googleapis.com/auth/youtube"
_API = "https://youtube.googleapis.com/youtube/v3"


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


def _bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _refusal(response: requests.Response) -> PlatformError:
    if is_outage(response):
        reason = TargetFailureReason.NETWORK
    else:
        reason = TargetFailureReason.REJECTED_BY_PLATFORM
    return PlatformError(reason, f"YouTube answered {response.status_code}.")
