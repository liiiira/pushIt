"""The adapter of each platform (docs/BACKEND.md §5, Sandbox platforms).

A real adapter speaks for its platform once it exists and this server has its
keys: YouTube, Instagram and TikTok so far, and Bluesky once turned on.
Otherwise the sandbox stands in, but only where `PLATFORMS_SANDBOX` allows
it: local runs, tests and the demo server. Production refuses to start with it
on, so a platform with no real adapter is unavailable there.
"""

from django.conf import settings

from pushit.core.choices import Platform
from pushit.platforms.adapter import PlatformAdapter, PlatformError
from pushit.platforms.bluesky import BlueskyAdapter
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.instagram import InstagramAdapter
from pushit.platforms.sandbox import SandboxAdapter
from pushit.platforms.tiktok import TikTokAdapter
from pushit.platforms.youtube import YoutubeAdapter

# Real whatever the settings; tests put their own here.
_REAL: dict[Platform, PlatformAdapter] = {}
_YOUTUBE = YoutubeAdapter()
_INSTAGRAM = InstagramAdapter()
_BLUESKY = BlueskyAdapter()
_TIKTOK = TikTokAdapter()
_SANDBOX: dict[Platform, PlatformAdapter] = {
    platform: SandboxAdapter(platform) for platform in Platform
}


class PlatformUnavailableError(PlatformError):
    """No adapter may speak for this platform here. Accounts and targets made
    while it had one (a copied database, a withdrawn adapter) fail as
    `unknown`, like any platform error: renewal tries again later, a target or
    step fails, a revocation is logged."""

    def __init__(self, message: str) -> None:
        super().__init__(TargetFailureReason.UNKNOWN, message)


def is_available(platform: Platform) -> bool:
    return _real_adapter(platform) is not None or settings.PLATFORMS_SANDBOX


def has_our_consent_page(platform: Platform) -> bool:
    """The sandbox stands in for the platform, so pushIt shows the consent
    screen itself; a real platform shows its own."""
    return _real_adapter(platform) is None and settings.PLATFORMS_SANDBOX


def adapter_for(platform: Platform) -> PlatformAdapter:
    if (real := _real_adapter(platform)) is not None:
        return real
    if settings.PLATFORMS_SANDBOX:
        return _SANDBOX[platform]
    message = f"No adapter for {platform.label} here."
    raise PlatformUnavailableError(message)


def _real_adapter(platform: Platform) -> PlatformAdapter | None:
    """Asked at each call, so it follows the settings."""
    if platform in _REAL:
        return _REAL[platform]
    if platform == Platform.YOUTUBE and settings.YOUTUBE_CLIENT_ID:
        return _YOUTUBE
    if platform == Platform.INSTAGRAM and settings.META_APP_ID:
        return _INSTAGRAM
    if platform == Platform.BLUESKY and settings.BLUESKY_ENABLED:
        return _BLUESKY
    if platform == Platform.TIKTOK and settings.TIKTOK_CLIENT_KEY:
        return _TIKTOK
    return None
