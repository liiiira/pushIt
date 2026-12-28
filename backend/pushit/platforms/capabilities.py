"""What pushIt can do on each platform (docs/DOMAIN.md §2).

Twin of lib/domain/rules/platform_capabilities.dart. Both sides run
docs/api/cases/capabilities.json.
"""

from dataclasses import dataclass

from pushit.core.choices import AccountMode, Platform
from pushit.platforms.choices import DeleteMethod, EditableField


@dataclass(frozen=True)
class PlatformCapability:
    platform: Platform
    publish_method: AccountMode
    delete_method: DeleteMethod
    editable_fields: frozenset[EditableField] = frozenset()
    requires_paid_plan: bool = False


def _automatic(
    platform: Platform, *fields: EditableField, requires_paid_plan: bool = False
) -> PlatformCapability:
    return PlatformCapability(
        platform=platform,
        publish_method=AccountMode.AUTOMATIC,
        delete_method=DeleteMethod.AUTOMATIC,
        editable_fields=frozenset(fields),
        requires_paid_plan=requires_paid_plan,
    )


_CAPABILITIES = {
    capability.platform: capability
    for capability in (
        _automatic(Platform.YOUTUBE, EditableField.TITLE, EditableField.CAPTION),
        _automatic(Platform.INSTAGRAM),
        # Until TikTok's audit, only private posts on private accounts. The
        # API has no delete.
        PlatformCapability(
            platform=Platform.TIKTOK,
            publish_method=AccountMode.AUTOMATIC,
            delete_method=DeleteMethod.ASSISTED,
        ),
        _automatic(Platform.FACEBOOK, EditableField.CAPTION),
        _automatic(Platform.THREADS),
        _automatic(Platform.LINKEDIN, EditableField.CAPTION),
        _automatic(Platform.BLUESKY),
        _automatic(Platform.X, requires_paid_plan=True),
    )
}


def capability_of(platform: Platform) -> PlatformCapability:
    return _CAPABILITIES[platform]


def gives_numbers(platform: Platform) -> bool:
    """TikTok's API gives no views, likes or comments for a post. The server's
    concern only: the app shows numbers where a target has some."""
    return platform != Platform.TIKTOK
