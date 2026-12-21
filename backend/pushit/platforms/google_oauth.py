"""Google's OAuth 2.0 for web server apps, as YouTube's sign-in uses it.

https://developers.google.com/youtube/v3/guides/auth/server-side-web-apps
"""

import datetime as dt
import logging
from dataclasses import dataclass
from http import HTTPStatus
from urllib.parse import urlencode

import requests
from django.utils import timezone

from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.http import Http, is_outage, json_of, send

logger = logging.getLogger(__name__)

_AUTHORIZE = "https://accounts.google.com/o/oauth2/v2/auth"
_TOKEN = "https://oauth2.googleapis.com/token"  # noqa: S105 (an address)
_REVOKE = "https://oauth2.googleapis.com/revoke"


@dataclass(frozen=True)
class GoogleClient:
    """pushIt's OAuth client, of type Web application."""

    client_id: str
    client_secret: str


def authorization_url(
    client: GoogleClient,
    *,
    scope: str,
    state: str,
    redirect_uri: str,
    code_challenge: str,
) -> str:
    query = {
        "client_id": client.client_id,
        "redirect_uri": redirect_uri,
        "response_type": "code",
        "scope": scope,
        "state": state,
        "code_challenge": code_challenge,
        "code_challenge_method": "S256",
        # Google gives a refresh token only to an offline app, and from the
        # second sign-in on only when it asks for consent again.
        "access_type": "offline",
        "prompt": "consent select_account",
    }
    return f"{_AUTHORIZE}?{urlencode(query)}"


def exchange_code(
    http: Http,
    client: GoogleClient,
    *,
    scope: str,
    code: str,
    redirect_uri: str,
    code_verifier: str,
) -> Credentials:
    """The tokens behind the code. Refused without the scope (Google lets the
    creator untick it) or without a refresh token."""
    grant = _ask_for_tokens(
        http,
        client,
        grant_type="authorization_code",
        code=code,
        redirect_uri=redirect_uri,
        code_verifier=code_verifier,
    )
    if scope not in grant.get("scope", "").split() or not grant.get("refresh_token"):
        message = "Google granted no lasting access to what pushIt asked for."
        raise PlatformError(TargetFailureReason.REJECTED_BY_PLATFORM, message)
    return Credentials(
        access_token=grant["access_token"],
        refresh_token=grant["refresh_token"],
        expires_at=_sign_in_ends_at(grant),
    )


def access_token(http: Http, client: GoogleClient, credentials: Credentials) -> str:
    """A new access token. Google's last an hour, so each adapter call asks
    for its own instead of trusting the stored one."""
    if not credentials.refresh_token:
        message = "No refresh token."
        raise PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, message)
    grant = _ask_for_tokens(
        http,
        client,
        grant_type="refresh_token",
        refresh_token=credentials.refresh_token,
    )
    return grant["access_token"]


def revoke(http: Http, credentials: Credentials) -> None:
    """Ends pushIt's access to the Google account: not this token's only, but
    every token the project has for it. A token already dead is fine."""
    token = credentials.refresh_token or credentials.access_token
    response = send(http, "POST", _REVOKE, data={"token": token})
    if response.status_code in (HTTPStatus.OK, HTTPStatus.BAD_REQUEST):
        return
    raise _refusal(response)


def _ask_for_tokens(http: Http, client: GoogleClient, **grant: str) -> dict:
    data = {"client_id": client.client_id, "client_secret": client.client_secret}
    response = send(http, "POST", _TOKEN, data=data | grant)
    if response.status_code != HTTPStatus.OK:
        raise _refusal(response)
    body = json_of(response)
    if not body.get("access_token"):
        message = "Google's answer has no access token."
        raise PlatformError(TargetFailureReason.UNKNOWN, message)
    return body


def _sign_in_ends_at(grant: dict) -> dt.datetime | None:
    """When the refresh token ends, if Google says so; never `expires_in`,
    which is the access token's hour."""
    seconds = grant.get("refresh_token_expires_in")
    return timezone.now() + dt.timedelta(seconds=int(seconds)) if seconds else None


def _refusal(response: requests.Response) -> PlatformError:
    if is_outage(response):
        message = f"Google answered {response.status_code}."
        return PlatformError(TargetFailureReason.NETWORK, message)
    code = json_of(response).get("error", "")
    if code == "invalid_grant":
        return PlatformError(TargetFailureReason.SIGN_IN_EXPIRED, code)
    # invalid_client, redirect_uri_mismatch…: our set-up, not the creator's.
    logger.error("Google refused pushIt's OAuth client: %s", code)
    return PlatformError(
        TargetFailureReason.UNKNOWN, f"Google: {response.status_code} {code}"
    )
