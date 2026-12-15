"""Meta's Graph API and its Unified login, as Instagram uses them.

https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-unified-login/authentication
"""

import datetime as dt
from dataclasses import dataclass
from http import HTTPStatus
from typing import Any
from urllib.parse import urlencode

import requests
from django.utils import timezone

from pushit.platforms.adapter import Credentials, PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.http import Http, is_outage, json_of, send

_VERSION = "v27.0"
_GRAPH = f"https://graph.facebook.com/{_VERSION}"
_AUTHORIZE = f"https://www.facebook.com/{_VERSION}/dialog/oauth"

# error.code, https://developers.facebook.com/docs/graph-api/guides/error-handling
_SIGN_IN_ENDED = frozenset({102, 190})
# Meta's own trouble (1, 2), then too many calls.
_TRY_LATER = frozenset({1, 2, 4, 17, 32, 341, 613})
_NO_PERMISSION = 10
_PERMISSIONS = range(200, 300)
# "Object does not exist, cannot be loaded due to missing permissions, or does
# not support this operation": code, then subcode.
_NO_SUCH_OBJECT = (100, 33)


@dataclass(frozen=True)
class MetaApp:
    """pushIt's Meta app, and the login configuration that says what it asks
    the creator for."""

    app_id: str
    app_secret: str
    config_id: str


def authorization_url(app: MetaApp, *, state: str, redirect_uri: str) -> str:
    query = {
        "client_id": app.app_id,
        "config_id": app.config_id,
        "redirect_uri": redirect_uri,
        "response_type": "code",
        "state": state,
    }
    return f"{_AUTHORIZE}?{urlencode(query)}"


def exchange_code(
    http: Http, app: MetaApp, *, code: str, redirect_uri: str
) -> Credentials:
    """The system user's token behind the code. Meta gives no refresh token:
    the login configuration says whether the sign-in ever ends."""
    data = {
        "client_id": app.app_id,
        "client_secret": app.app_secret,
        "code": code,
        "redirect_uri": redirect_uri,
    }
    response = send(http, "POST", f"{_GRAPH}/oauth/access_token", data=data)
    if response.status_code != HTTPStatus.OK:
        raise refusal(response)
    grant = json_of(response)
    if not grant.get("access_token"):
        message = "Meta's answer has no access token."
        raise PlatformError(TargetFailureReason.UNKNOWN, message)
    seconds = grant.get("expires_in")
    ends = timezone.now() + dt.timedelta(seconds=int(seconds)) if seconds else None
    return Credentials(grant["access_token"], refresh_token=None, expires_at=ends)


def revoke(http: Http, token: str) -> None:
    """Withdraws all the creator let pushIt do. A sign-in already over is
    fine."""
    response = call(http, "DELETE", "me/permissions", token)
    if response.status_code == HTTPStatus.OK:
        return
    error = refusal(response)
    if error.reason != TargetFailureReason.SIGN_IN_EXPIRED:
        raise error


def call(
    http: Http, method: str, path: str, token: str, **kwargs: Any
) -> requests.Response:
    headers = {"Authorization": f"Bearer {token}"}
    return send(http, method, f"{_GRAPH}/{path}", headers=headers, **kwargs)


def ask(http: Http, method: str, path: str, token: str, **kwargs: Any) -> dict:
    """The answer's body, or the refusal as an error."""
    response = call(http, method, path, token, **kwargs)
    if response.status_code != HTTPStatus.OK:
        raise refusal(response)
    return json_of(response)


def is_no_such_object(response: requests.Response) -> bool:
    """Gone, or no longer ours to see: Meta doesn't say which."""
    error = _error_of(response)
    return (error.get("code"), error.get("error_subcode")) == _NO_SUCH_OBJECT


def is_not_permitted(response: requests.Response) -> bool:
    """The sign-in doesn't carry the permission this needs."""
    code = _error_of(response).get("code")
    return code == _NO_PERMISSION or code in _PERMISSIONS


def refusal(response: requests.Response) -> PlatformError:
    error = _error_of(response)
    code = error.get("code")
    if is_outage(response) or code in _TRY_LATER or error.get("is_transient"):
        reason = TargetFailureReason.NETWORK
    elif code in _SIGN_IN_ENDED or response.status_code == HTTPStatus.UNAUTHORIZED:
        reason = TargetFailureReason.SIGN_IN_EXPIRED
    else:
        reason = TargetFailureReason.REJECTED_BY_PLATFORM
    # Never Meta's sentence: it may quote the request.
    words = ["Meta:", response.status_code, code, error.get("error_subcode")]
    return PlatformError(reason, " ".join(str(word) for word in words if word))


def _error_of(response: requests.Response) -> dict[str, Any]:
    error = json_of(response).get("error")
    return error if isinstance(error, dict) else {}
