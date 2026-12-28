"""What pushIt asks of a platform (docs/BACKEND.md §5).

Adapters get credentials as arguments and never read the database. Every method
that talks to the platform raises PlatformError when it fails.
"""

import datetime as dt
from dataclasses import dataclass
from typing import Protocol, runtime_checkable

from pushit.platforms.capabilities import PlatformCapability
from pushit.platforms.choices import RemoteStatus, TargetFailureReason, TikTokPrivacy


@dataclass(frozen=True)
class Credentials:
    """What an adapter needs to act on the platform; never sent to the app (R7)."""

    access_token: str
    refresh_token: str | None
    # When the sign-in ends: the refresh token's end, where there is one.
    expires_at: dt.datetime | None
    # When the access token ends, where it ends first and the adapter calls
    # with it (Bluesky's 2 hours): it is renewed before a call. None where
    # the adapter gets its own, or the token is the sign-in.
    access_expires_at: dt.datetime | None = None


@dataclass(frozen=True)
class Connection:
    """A newly approved account."""

    handle: str
    label: str
    # A key such as "channel", "page" or "creator", not display text.
    account_type: str
    credentials: Credentials


@dataclass(frozen=True)
class TikTokOptions:
    privacy: TikTokPrivacy
    allow_comments: bool = False
    allow_duet: bool = False
    allow_stitch: bool = False
    # Commercial content: the creator's own brand ("Promotional content"),
    # another's ("Paid partnership"), or both.
    your_brand: bool = False
    branded_content: bool = False


@dataclass(frozen=True)
class TikTokCreator:
    """What a TikTok account may post now (TikTok's creator_info): the
    composer offers only these choices (D7)."""

    username: str
    nickname: str
    # In TikTok's order; never empty for an account that may post.
    privacy_options: tuple[TikTokPrivacy, ...]
    # Turned off in TikTok's own settings: the composer greys them out.
    comments_off: bool
    duet_off: bool
    stitch_off: bool
    # None when the platform names no longest video.
    max_duration: dt.timedelta | None


@dataclass(frozen=True)
class PublishRequest:
    # pushIt's id for this post on this platform, the same on every attempt, so
    # exists() can find a post whose answer was lost.
    reference: str
    video_url: str
    caption: str
    title: str | None = None
    cover_at: dt.timedelta = dt.timedelta()
    tiktok: TikTokOptions | None = None
    # The video's size in pixels, for platforms that lay it out before playing.
    width: int | None = None
    height: int | None = None
    # For platforms whose limit is the account's own (TikTok's).
    duration: dt.timedelta | None = None


@dataclass(frozen=True)
class RemotePost:
    post_id: str
    status: RemoteStatus
    url: str | None = None


@dataclass(frozen=True)
class RemoteStats:
    views: int
    likes: int
    comments: int


class PlatformError(Exception):
    """The platform refused or could not be reached; reason is shown on the target."""

    def __init__(self, reason: TargetFailureReason, message: str = "") -> None:
        self.reason = reason
        super().__init__(message or reason.value)


class NotPermittedError(PlatformError):
    """The platform does this, but not for pushIt: only the creator can. Asking
    again never helps."""

    def __init__(self, message: str = "") -> None:
        super().__init__(TargetFailureReason.REJECTED_BY_PLATFORM, message)


class PlatformAdapter(Protocol):
    @property
    def capabilities(self) -> PlatformCapability: ...

    @property
    def revoking_ends_every_sign_in(self) -> bool:
        """Whether revoking one token ends all pushIt has for that account, the
        ones of a newer sign-in included."""
        ...

    def authorization_url(
        self, *, state: str, redirect_uri: str, code_challenge: str
    ) -> str:
        """Where the creator approves pushIt. code_challenge is PKCE S256."""
        ...

    def exchange_code(
        self, *, code: str, redirect_uri: str, code_verifier: str
    ) -> Connection: ...

    def refresh(self, credentials: Credentials) -> Credentials: ...

    def revoke(self, credentials: Credentials) -> None: ...

    def publish(self, credentials: Credentials, request: PublishRequest) -> RemotePost:
        """Not idempotent: ask exists() first when an earlier attempt was lost."""
        ...

    def status(self, credentials: Credentials, post_id: str) -> RemotePost: ...

    def exists(
        self, credentials: Credentials, request: PublishRequest
    ) -> RemotePost | None:
        """What an earlier publish() of this request made, if anything."""
        ...

    def edit(
        self,
        credentials: Credentials,
        post_id: str,
        *,
        title: str | None,
        caption: str | None,
    ) -> None: ...

    def delete(self, credentials: Credentials, post_id: str) -> None:
        """Deleting a post that is already gone succeeds."""
        ...

    def stats(self, credentials: Credentials, post_id: str) -> RemoteStats: ...


@runtime_checkable
class PasswordSignIn(Protocol):
    """A platform whose creators sign in on pushIt's own page instead of the
    platform's consent page: Bluesky, with an app password."""

    def sign_in(self, *, identifier: str, password: str) -> str:
        """Signs in; returns the code exchange_code takes once. The password
        is never kept."""
        ...


@runtime_checkable
class TikTokCreatorInfo(Protocol):
    """An adapter that reads what a TikTok account may post (D7)."""

    def creator(self, credentials: Credentials) -> TikTokCreator: ...
