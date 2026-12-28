"""Edit everywhere (docs/API.md §4.6, Edit; spec F11).

The post is saved first, so platforms not yet published take the edit when
they publish. Then each platform that has the post (published, or still
processing) is asked, outside any lock, for the fields it can edit.
"""

import uuid
from dataclasses import dataclass, replace

from django.db import transaction

from pushit.core.choices import Platform, in_platform_order
from pushit.core.errors import refused
from pushit.platforms.adapter import PlatformError
from pushit.platforms.capabilities import capability_of
from pushit.platforms.choices import EditableField
from pushit.platforms.registry import adapter_for
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.posts.rules import ON_PLATFORM, check_edited_caption
from pushit.posts.selectors import found
from pushit.publishing.calls import check_sign_in, credentials_of
from pushit.publishing.choices import EditOutcome
from pushit.users.models import User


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
            raise refused("id", "draft")
        targets = list(post.targets.exclude(status=TargetStatus.REMOVED))
        if caption is not None:
            _refuse_too_long(caption, post, targets)
        _write(post, title=title, caption=caption, targets=targets)
    results = {}
    for target in targets:
        platform = Platform(target.platform)
        editable = capability_of(platform).editable_fields & sent
        if target.status not in ON_PLATFORM:
            results[platform] = EditOutcome.APPLIED
        elif not editable:
            results[platform] = EditOutcome.NOT_SUPPORTED
        else:
            results[platform] = _ask(
                target,
                title=title if EditableField.TITLE in editable else None,
                caption=caption if EditableField.CAPTION in editable else None,
            )
    return [
        EditResult(platform, results[platform])
        for platform in in_platform_order(results)
    ]


def _refuse_too_long(caption: str, post: Post, targets: list[PostTarget]) -> None:
    issues = check_edited_caption(
        caption,
        copies=post.copies,
        targets={
            Platform(target.platform): TargetStatus(target.status) for target in targets
        },
    )
    if issues:
        raise refused("caption", "captionTooLong")


def _ask(target: PostTarget, *, title: str | None, caption: str | None) -> EditOutcome:
    """Only the fields this platform can edit; no lock is held."""
    credentials = credentials_of(target)
    if credentials is None:
        return EditOutcome.FAILED
    try:
        adapter_for(Platform(target.platform)).edit(
            credentials, target.remote_id, title=title, caption=caption
        )
    except PlatformError as error:
        # Renews a refused sign-in for the creator's next try, or ends it.
        check_sign_in(target, credentials, error)
        return EditOutcome.FAILED
    return EditOutcome.APPLIED


def _write(
    post: Post, *, title: str | None, caption: str | None, targets: list[PostTarget]
) -> None:
    """As the app's fake does: the post's title, whatever its platforms, the
    shared caption, and YouTube's own text. Other copies keep their own
    text."""
    if title is not None:
        post.title = title
    if caption is not None:
        post.caption = caption
        post.copies = [
            replace(c, text=caption) if c.platform == Platform.YOUTUBE else c
            for c in post.copies
        ]
    post.save(update_fields=["title", "caption", "copies"])
