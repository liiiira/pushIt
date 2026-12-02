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

    def as_json(self) -> dict:
        """The shape of docs/api/cases/capabilities.json."""
        return {
            "name": self.platform.value,
            "publish_method": self.publish_method.value,
            "delete_method": self.delete_method.value,
            "editable_fields": [
                field.value for field in EditableField if field in self.editable_fields
            ],
            "requires_paid_plan": self.requires_paid_plan,
        }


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


def _assisted(platform: Platform) -> PlatformCapability:
    return PlatformCapability(
        platform=platform,
        publish_method=AccountMode.ASSISTED,
        delete_method=DeleteMethod.ASSISTED,
    )


_CAPABILITIES = {
    capability.platform: capability
    for capability in (
        _automatic(Platform.YOUTUBE, EditableField.TITLE, EditableField.CAPTION),
        # Automatic once Meta approves the app.
        _assisted(Platform.INSTAGRAM),
        # Automatic publishing after TikTok's audit; the API has no delete.
        _assisted(Platform.TIKTOK),
        _automatic(Platform.FACEBOOK, EditableField.CAPTION),
        _automatic(Platform.THREADS),
        _automatic(Platform.LINKEDIN, EditableField.CAPTION),
        _automatic(Platform.BLUESKY),
        _automatic(Platform.X, requires_paid_plan=True),
    )
}


def capability_of(platform: Platform) -> PlatformCapability:
    return _CAPABILITIES[platform]
