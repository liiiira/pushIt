"""Bluesky as the adapter sees it: the public AppView, the PLC directory, the
creator's PDS, the video service and our storage, answering over a fake HTTP
client. It keeps state, so a test checks what is on Bluesky, not which calls
were made.

Errors are worded as the real services worded them on 22 December 2026.
"""

import base64
import json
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

APPVIEW = "https://public.api.bsky.app/xrpc"
PLC = "https://plc.directory"
PDS_HOST = "puffball.us-east.host.bsky.network"
PDS = f"https://{PDS_HOST}/xrpc"
VIDEO = "https://video.bsky.app/xrpc"
DID = "did:plc:creator0000000000000000"
HANDLE = "lyes.bsky.social"
APP_PASSWORD = "abcd-efgh-ijkl-mnop"
ACCOUNT_PASSWORD = "the account's own password"
POST = "app.bsky.feed.post"
# Seconds since 1970; access tokens last 2 hours, refresh tokens 90 days.
ISSUED_AT = 1_797_940_800  # 22 December 2026, noon UTC
ACCESS_LASTS = 2 * 3600
REFRESH_LASTS = 90 * 86400


def token(scope: str, *, exp: int, sub: str = DID) -> str:
    """A JWT as the PDS makes them; the adapter reads it, never checks it."""

    def part(data: dict) -> str:
        return base64.urlsafe_b64encode(json.dumps(data).encode()).decode().rstrip("=")

    claims = {"scope": scope, "sub": sub, "iat": exp - 60, "exp": exp}
    claims["jti"] = secrets.token_hex(4)
    return f"{part({'typ': 'at+jwt', 'alg': 'ES256K'})}.{part(claims)}.c2lnbmF0dXJl"


def error(status: int, name: str, message: str = "") -> requests.Response:
    return answer(status, {"error": name, "message": message or name})


@dataclass
class Job:
    state: str = "JOB_STATE_ENCODING"
    blob: dict | None = None
    message: str = ""


@dataclass
class FakeBluesky(Failures):
    video: bytes = b"0123456789"
    display_name: str = "Lyes makes"
    # The scope of a session the password opens.
    app_password_scope: str = "com.atproto.appPass"
    now: int = ISSUED_AT
    # What a job becomes once the video is in: done at once, or never.
    jobs_become: str = "JOB_STATE_COMPLETED"
    can_upload: bool = True
    jobs: dict[str, Job] = field(default_factory=dict)
    # The job each uploaded video got, by its bytes: a second upload of the
    # same video is told it exists already.
    uploaded: dict[bytes, str] = field(default_factory=dict)
    # What is on Bluesky, by record key.
    records: dict[str, dict] = field(default_factory=dict)
    likes: int = 4
    replies: int = 2
    # Live tokens; a refresh or a deleted session ends one.
    access: set[str] = field(default_factory=set)
    refresh: set[str] = field(default_factory=set)
    service_tokens: set[str] = field(default_factory=set)

    def sign_in_tokens(self, *, scope: str = "com.atproto.appPass") -> dict:
        access = token(scope, exp=self.now + ACCESS_LASTS)
        refresh = token("com.atproto.refresh", exp=self.now + REFRESH_LASTS)
        self.access.add(access)
        self.refresh.add(refresh)
        return {"accessJwt": access, "refreshJwt": refresh}

    def record_of(self, rkey: str) -> dict:
        return self.records[rkey]

    def _answer(self, method: str, url: str, kwargs: dict) -> requests.Response:
        if url == VIDEO_URL:
            return stored_video(self.video, kwargs.get("headers", {}))
        path = url.split("?", maxsplit=1)[0]
        query = query_of(url) | {k: str(v) for k, v in kwargs.get("params", {}).items()}
        handlers = {
            f"{APPVIEW}/com.atproto.identity.resolveHandle": self._resolve,
            f"{APPVIEW}/app.bsky.actor.getProfile": self._profile,
            f"{APPVIEW}/app.bsky.feed.getPosts": self._posts,
            f"{PLC}/{DID}": self._did_document,
            f"{PDS}/com.atproto.server.createSession": self._create_session,
            f"{PDS}/com.atproto.server.refreshSession": self._refresh_session,
            f"{PDS}/com.atproto.server.deleteSession": self._delete_session,
            f"{PDS}/com.atproto.server.getServiceAuth": self._service_auth,
            f"{PDS}/com.atproto.repo.getRecord": self._get_record,
            f"{PDS}/com.atproto.repo.createRecord": self._create_record,
            f"{PDS}/com.atproto.repo.deleteRecord": self._delete_record,
            f"{VIDEO}/app.bsky.video.uploadVideo": self._upload,
            f"{VIDEO}/app.bsky.video.getJobStatus": self._job_status,
        }
        if path not in handlers:
            return answer(404, {"error": "NotFound"})
        return handlers[path](method, query, kwargs)

    # The AppView and the directory: public, no token.

    def _resolve(self, method: str, query: dict, kwargs: dict) -> requests.Response:
        assert "Authorization" not in kwargs.get("headers", {})
        if query["handle"] != HANDLE:
            return error(400, "InvalidRequest", "Unable to resolve handle")
        return answer(200, {"did": DID})

    def _profile(self, method: str, query: dict, kwargs: dict) -> requests.Response:
        assert query["actor"] == DID
        profile = {"did": DID, "handle": HANDLE}
        if self.display_name:
            profile["displayName"] = self.display_name
        return answer(200, profile)

    def _posts(self, method: str, query: dict, kwargs: dict) -> requests.Response:
        uri = query["uris"]
        rkey = uri.rsplit("/", 1)[1]
        if uri != f"at://{DID}/{POST}/{rkey}" or rkey not in self.records:
            return answer(200, {"posts": []})
        post = {
            "uri": uri,
            "likeCount": self.likes,
            "replyCount": self.replies,
            "repostCount": 1,
            "quoteCount": 0,
        }
        return answer(200, {"posts": [post]})

    def _did_document(
        self, method: str, query: dict, kwargs: dict
    ) -> requests.Response:
        service = {
            "id": "#atproto_pds",
            "type": "AtprotoPersonalDataServer",
            "serviceEndpoint": f"https://{PDS_HOST}",
        }
        return answer(200, {"id": DID, "service": [service]})

    # The PDS.

    def _create_session(
        self, method: str, query: dict, kwargs: dict
    ) -> requests.Response:
        body = kwargs["json"]
        if body["identifier"] not in (DID, HANDLE):
            return error(
                401, "AuthenticationRequired", "Invalid identifier or password"
            )
        if body["password"] == APP_PASSWORD:
            scope = self.app_password_scope
        elif body["password"] == ACCOUNT_PASSWORD:
            scope = "com.atproto.access"
        else:
            return error(
                401, "AuthenticationRequired", "Invalid identifier or password"
            )
        tokens = self.sign_in_tokens(scope=scope)
        return answer(200, tokens | {"did": DID, "handle": HANDLE, "active": True})

    def _refresh_session(
        self, method: str, query: dict, kwargs: dict
    ) -> requests.Response:
        assert method == "POST"
        used = self._bearer(kwargs)
        if used not in self.refresh:
            return error(400, "ExpiredToken", "Token has been revoked")
        self.refresh.discard(used)
        tokens = self.sign_in_tokens()
        return answer(200, tokens | {"did": DID, "handle": HANDLE, "active": True})

    def _delete_session(
        self, method: str, query: dict, kwargs: dict
    ) -> requests.Response:
        used = self._bearer(kwargs)
        if used not in self.refresh:
            return error(400, "ExpiredToken", "Token has been revoked")
        self.refresh.discard(used)
        return answer(200, b"")

    def _service_auth(
        self, method: str, query: dict, kwargs: dict
    ) -> requests.Response:
        if (refused := self._signed_out(kwargs)) is not None:
            return refused
        assert query["aud"] == f"did:web:{PDS_HOST}", query
        assert query["lxm"] == "com.atproto.repo.uploadBlob", query
        assert int(query["exp"]) <= self.now + 3600, "a service token lasts minutes"
        service = f"service-{secrets.token_hex(4)}"
        self.service_tokens.add(service)
        return answer(200, {"token": service})

    def _get_record(self, method: str, query: dict, kwargs: dict) -> requests.Response:
        assert (query["repo"], query["collection"]) == (DID, POST)
        if query["rkey"] not in self.records:
            message = f"Could not locate record: at://{DID}/{POST}/{query['rkey']}"
            return error(400, "RecordNotFound", message)
        return answer(200, {"value": self.records[query["rkey"]]})

    def _create_record(
        self, method: str, query: dict, kwargs: dict
    ) -> requests.Response:
        if (refused := self._signed_out(kwargs)) is not None:
            return refused
        body = kwargs["json"]
        assert (body["repo"], body["collection"]) == (DID, POST)
        rkey = body["rkey"]
        if rkey in self.records:
            return error(400, "InvalidRequest", "Record already exists")
        record = body["record"]
        assert record["$type"] == POST
        assert len(record["text"]) <= 300, "Bluesky refuses longer text"
        self.records[rkey] = record
        uri = f"at://{DID}/{POST}/{rkey}"
        return answer(200, {"uri": uri, "cid": "bafyrecord"})

    def _delete_record(
        self, method: str, query: dict, kwargs: dict
    ) -> requests.Response:
        if (refused := self._signed_out(kwargs)) is not None:
            return refused
        body = kwargs["json"]
        assert (body["repo"], body["collection"]) == (DID, POST)
        self.records.pop(body["rkey"], None)
        return answer(200, {})

    # The video service.

    def _upload(self, method: str, query: dict, kwargs: dict) -> requests.Response:
        assert self._bearer(kwargs) in self.service_tokens, "a service token"
        assert kwargs["headers"]["Content-Type"] == "video/mp4"
        assert query["did"] == DID
        if not self.can_upload:
            return answer(
                400,
                {
                    "did": DID,
                    "error": "unconfirmed_email",
                    "message": "Please confirm your email address.",
                    "jobId": "",
                    "state": "",
                },
            )
        body = kwargs["data"]
        sent = b""
        while part := body.read(4):
            sent += part
            self.after_a_part()
        assert sent == self.video
        if (job_id := self.uploaded.get(sent)) is not None:
            existing = {"did": DID, "jobId": job_id, "state": self.jobs[job_id].state}
            return answer(409, existing | {"error": "already_exists"})
        job_id = f"job-{len(self.jobs) + 1}"
        self.uploaded[sent] = job_id
        job = Job()
        if self.jobs_become == "JOB_STATE_COMPLETED":
            job = Job("JOB_STATE_COMPLETED", {"$type": "blob", "size": len(sent)})
        elif self.jobs_become == "JOB_STATE_FAILED":
            job = Job("JOB_STATE_FAILED", message="Video is too long")
        self.jobs[job_id] = job
        return answer(200, {"did": DID, "jobId": job_id, "state": "JOB_STATE_CREATED"})

    def _job_status(self, method: str, query: dict, kwargs: dict) -> requests.Response:
        job = self.jobs.get(query["jobId"])
        if job is None:
            body = {"did": "", "error": "invalid jobId", "jobId": "", "state": ""}
            return answer(400, body)
        status: dict[str, Any] = {"jobId": query["jobId"], "did": DID}
        status["state"] = job.state
        if job.blob is not None:
            status["blob"] = job.blob
        if job.message:
            status["error"] = job.message
        return answer(200, {"jobStatus": status})

    def _signed_out(self, kwargs: dict) -> requests.Response | None:
        if self._bearer(kwargs) not in self.access:
            return error(400, "ExpiredToken", "Token has expired")
        return None

    @staticmethod
    def _bearer(kwargs: dict) -> str:
        return (
            kwargs.get("headers", {}).get("Authorization", "").removeprefix("Bearer ")
        )
