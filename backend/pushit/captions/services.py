"""Caption suggestions (docs/API.md §4.7): one variant per platform, for
Pro and Studio. A language model writes them where one is set up, up to a
number a day per creator; the templates stand in for whatever it can't give."""

import datetime as dt
from collections.abc import Iterable
from dataclasses import dataclass

from django.conf import settings
from django.core.cache import cache
from django.utils import timezone

from pushit.billing.services import entitlements_for
from pushit.captions import writer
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
    ordered = in_platform_order(set(platforms))
    written = _written(user, caption, ordered)
    return [
        Suggestion(platform, written.get(platform) or variant_for(platform, caption))
        for platform in ordered
    ]


def _written(
    user: User, caption: str, platforms: list[Platform]
) -> dict[Platform, str]:
    """What the model writes, while the creator has requests left today: a
    free service's quota is shared by every creator on the server."""
    if not writer.is_set_up() or not caption.strip() or not platforms:
        return {}
    key = f"captions:written:{user.pk}:{timezone.now().date().isoformat()}"
    cache.add(key, 0, timeout=int(dt.timedelta(days=1).total_seconds()))
    if cache.incr(key) > settings.CAPTIONS_AI_DAILY:
        return {}
    return writer.write(caption, platforms)
