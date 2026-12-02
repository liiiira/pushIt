"""The adapter of each platform. Real ones replace the sandbox in Phase 3."""

from pushit.core.choices import Platform
from pushit.platforms.adapter import PlatformAdapter
from pushit.platforms.sandbox import SandboxAdapter

_ADAPTERS: dict[Platform, PlatformAdapter] = {
    platform: SandboxAdapter(platform) for platform in Platform
}


def adapter_for(platform: Platform) -> PlatformAdapter:
    return _ADAPTERS[platform]
