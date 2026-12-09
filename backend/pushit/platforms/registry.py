"""The adapter of each platform (docs/BACKEND.md §5, Sandbox platforms).

A real adapter speaks for its platform once it exists (Phase 3). Until then
the sandbox stands in, but only where `PLATFORMS_SANDBOX` allows it: local
runs and tests. Production refuses to start with it on, so a platform with no
real adapter is unavailable there.
"""

from django.conf import settings

from pushit.core.choices import Platform
from pushit.platforms.adapter import PlatformAdapter, PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.sandbox import SandboxAdapter

_REAL: dict[Platform, PlatformAdapter] = {}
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
    return platform in _REAL or settings.PLATFORMS_SANDBOX


def has_our_consent_page(platform: Platform) -> bool:
    """The sandbox stands in for the platform, so pushIt shows the consent
    screen itself; a real platform shows its own."""
    return platform not in _REAL and settings.PLATFORMS_SANDBOX


def adapter_for(platform: Platform) -> PlatformAdapter:
    if platform in _REAL:
        return _REAL[platform]
    if settings.PLATFORMS_SANDBOX:
        return _SANDBOX[platform]
    message = f"No adapter for {platform.label} here."
    raise PlatformUnavailableError(message)
