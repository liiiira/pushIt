"""Edit everywhere (docs/API.md §4.6, Edit; spec F11).

The post is saved first, so platforms not yet published take the edit when
they publish. Then each platform that has the post (published, or still
processing) is asked, outside any lock, for the fields it can edit.
"""

import uuid
from dataclasses import dataclass

from django.db import transaction

from pushit.core.choices import Platform
from pushit.core.errors import ValidationFailed
from pushit.platforms.adapter import PlatformError
from pushit.platforms.capabilities import capability_of
from pushit.platforms.choices import EditableField
from pushit.platforms.registry import adapter_for
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.posts.selectors import found
from pushit.publishing.choices import EditOutcome
from pushit.publishing.services import credentials_of
from pushit.users.models import User

# The platform has the post: an edit must go to it.
_ON_PLATFORM = (TargetStatus.PUBLISHED, TargetStatus.PROCESSING)


@dataclass(frozen=True)
class EditResult:
    platform: Platform
    outcome: EditOutcome


def edit_everywhere(
    user: User, post_id: uuid.UUID, *, title: str | None, caption: str | None
) -> list[EditResult]:
    """In Platform order; removed platforms are not listed."""
    sent = {
        field
        for field, value in (
            (EditableField.TITLE, title),
            (EditableField.CAPTION, caption),
        )
        if value is not None
    }
    with transaction.atomic():
        post = found(
            Post.objects.select_for_update(of=("self",))
            .filter(user=user, pk=post_id)
            .first()
        )
        if post.is_draft:
            message = "id: draft"
            raise ValidationFailed(message, fields={"id": ["draft"]})
        targets = list(post.targets.exclude(status=TargetStatus.REMOVED))
        _write(post, title=title, caption=caption, targets=targets)
    results = {}
    for target in targets:
        platform = Platform(target.platform)
        editable = capability_of(platform).editable_fields & sent
        if target.status not in _ON_PLATFORM:
            results[platform] = EditOutcome.APPLIED
        elif not editable:
            results[platform] = EditOutcome.NOT_SUPPORTED
        else:
            results[platform] = _ask(
                target,
                title=title if EditableField.TITLE in editable else None,
                caption=caption if EditableField.CAPTION in editable else None,
            )
    order = list(Platform)
    return [
        EditResult(platform, results[platform])
        for platform in sorted(results, key=order.index)
    ]


def _ask(target: PostTarget, *, title: str | None, caption: str | None) -> EditOutcome:
    """Only the fields this platform can edit; no lock is held."""
    credentials = credentials_of(target)
    if credentials is None:
        return EditOutcome.FAILED
    try:
        adapter_for(Platform(target.platform)).edit(
            credentials, target.remote_id, title=title, caption=caption
        )
    except PlatformError:
        return EditOutcome.FAILED
    return EditOutcome.APPLIED


def _write(
    post: Post, *, title: str | None, caption: str | None, targets: list
) -> None:
    """As the app's fake does: the shared caption, and the YouTube copy's title
    and text. Titles are YouTube's: a post not on YouTube keeps none. Other
    copies keep their own text."""
    copies = list(post.copies)
    youtube = next((c for c in copies if c.get("platform") == Platform.YOUTUBE), None)
    on_youtube = any(t.platform == Platform.YOUTUBE for t in targets)
    if youtube is not None or (title is not None and on_youtube):
        edited = dict(
            youtube
            or {
                "platform": Platform.YOUTUBE.value,
                "title": None,
                "text": caption or post.caption,
            }
        )
        if title is not None:
            edited["title"] = title
        if caption is not None:
            edited["text"] = caption
        copies = [c for c in copies if c.get("platform") != Platform.YOUTUBE] + [edited]
    if caption is not None:
        post.caption = caption
    post.copies = copies
    post.save(update_fields=["caption", "copies", "updated_at"])
