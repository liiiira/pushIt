"""Caption suggestions (docs/API.md §4.7): one variant per platform, for
Pro and Studio."""

from collections.abc import Iterable
from dataclasses import dataclass

from pushit.billing.services import entitlements_for
from pushit.captions.templates import variant_for
from pushit.core.choices import Platform, in_platform_order
from pushit.core.errors import LimitReached
from pushit.users.models import User


@dataclass(frozen=True)
class Suggestion:
    platform: Platform
    text: str


def suggest(
    user: User, caption: str, platforms: Iterable[Platform]
) -> list[Suggestion]:
    """One variant per platform, in Platform order. Pro and Studio only."""
    if not entitlements_for(user).has_caption_variants:
        message = "Caption variants come with Pro and Studio."
        raise LimitReached(message)
    return [
        Suggestion(platform, variant_for(platform, caption))
        for platform in in_platform_order(set(platforms))
    ]
