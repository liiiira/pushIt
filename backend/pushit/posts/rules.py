"""The rules of posts, as pure functions (docs/DOMAIN.md §2).

Twins of lib/domain/rules. Both sides run the cases in docs/api/cases/.
"""

import datetime as dt
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass, field

from pushit.accounts.choices import AccountHealth
from pushit.billing.plans import Plan
from pushit.core.choices import Platform, in_platform_order
from pushit.core.limits import MAX_VIDEO_SIZE_BYTES
from pushit.platforms.capabilities import capability_of
from pushit.platforms.choices import EditableField, TikTokPrivacy
from pushit.platforms.limits import (
    caption_length,
    max_caption_length_for,
    max_duration_for,
)
from pushit.posts.choices import PostStatus, ScheduleProblem, TargetStatus
from pushit.posts.content import Copy

_IN_PROGRESS = {
    TargetStatus.UPLOADING,
    TargetStatus.PROCESSING,
    TargetStatus.AWAITING_USER,
}
_DONE = {TargetStatus.PUBLISHED, TargetStatus.REMOVED}
# The platform has the post: an edit must go to it.
ON_PLATFORM = frozenset({TargetStatus.PUBLISHED, TargetStatus.PROCESSING})


@dataclass(frozen=True)
class Schedule:
    """One time for every platform, or a time per platform."""

    same_time: dt.datetime | None = None
    per_platform: Mapping[Platform, dt.datetime | None] = field(default_factory=dict)

    def time_for(self, platform: Platform) -> dt.datetime | None:
        return self.same_time or self.per_platform.get(platform)


@dataclass(frozen=True)
class PlatformIssue:
    """Why a draft cannot go to a platform, or to any of them (a file too large)."""

    type: str
    platform: Platform | None = None
    details: Mapping[str, int] = field(default_factory=dict)


def check_platforms(
    platforms: Iterable[Platform],
    *,
    caption: str,
    copies: Sequence[Copy],
    size_bytes: int | None,
    duration: dt.timedelta | None,
    tiktok_privacy: TikTokPrivacy | None,
    health_by_platform: Mapping[Platform, AccountHealth],
    plan: Plan,
) -> list[PlatformIssue]:
    """The platform check (D8). An empty list means ready.

    Issues come in a stable order: the file size, then each selected platform in
    Platform order (connection, TikTok privacy, duration, caption, plan).
    """
    issues = []
    if size_bytes is not None and size_bytes > MAX_VIDEO_SIZE_BYTES:
        sizes = {"limit_bytes": MAX_VIDEO_SIZE_BYTES, "actual_bytes": size_bytes}
        issues.append(PlatformIssue("fileTooLarge", details=sizes))
    for platform in in_platform_order(set(platforms)):
        health = health_by_platform.get(platform, AccountHealth.EXPIRED)
        if health == AccountHealth.EXPIRED:
            issues.append(PlatformIssue("notConnected", platform))
        if platform == Platform.TIKTOK and tiktok_privacy is None:
            issues.append(PlatformIssue("privacyNotChosen"))
        limit = max_duration_for(platform)
        if duration is not None and duration > limit:
            times = {"limit_ms": _ms(limit), "actual_ms": _ms(duration)}
            issues.append(PlatformIssue("durationTooLong", platform, times))
        issues.extend(_too_long(caption_for(caption, copies, platform), platform))
        if capability_of(platform).requires_paid_plan and not plan.has_x:
            issues.append(PlatformIssue("paidPlanRequired", platform))
    return issues


def check_edited_caption(
    caption: str, *, copies: Sequence[Copy], targets: Mapping[Platform, TargetStatus]
) -> list[PlatformIssue]:
    """F5, Edit everywhere: the platforms the post's new caption is too long
    for, in Platform order. The others don't take it: removed, published where
    a caption cannot be edited, or with their own text. YouTube's own text is
    replaced (publishing.editing)."""
    issues = []
    for platform in in_platform_order(targets):
        status = targets[platform]
        copy = copy_for(copies, platform)
        has_own_text = copy is not None and copy.text is not None
        if (
            status == TargetStatus.REMOVED
            or (status in ON_PLATFORM and not _takes_caption_edits(platform))
            or (has_own_text and platform != Platform.YOUTUBE)
        ):
            continue
        issues.extend(_too_long(caption, platform))
    return issues


def _takes_caption_edits(platform: Platform) -> bool:
    return EditableField.CAPTION in capability_of(platform).editable_fields


def _too_long(text: str, platform: Platform) -> list[PlatformIssue]:
    length, limit = caption_length(text, platform), max_caption_length_for(platform)
    if length <= limit:
        return []
    lengths = {"limit": limit, "actual": length}
    return [PlatformIssue("captionTooLong", platform, lengths)]


def check_schedule(
    schedule: Schedule, *, platforms: Iterable[Platform], now: dt.datetime
) -> ScheduleProblem | None:
    """None when every platform has a time after now."""
    selected = list(platforms)
    if not selected:
        return ScheduleProblem.NO_PLATFORMS
    for platform in selected:
        at = schedule.time_for(platform)
        if at is None:
            return ScheduleProblem.MISSING_TIME
        if at <= now:
            return ScheduleProblem.IN_THE_PAST
    return None


def can_reschedule(targets: Iterable[TargetStatus], *, is_draft: bool) -> bool:
    """Reschedule and cancel are allowed only until publishing starts."""
    statuses = set(targets)
    return not is_draft and statuses == {TargetStatus.SCHEDULED}


def derive_post_status(
    targets: Iterable[TargetStatus], *, is_draft: bool
) -> PostStatus:
    """The overall status of a post. The API never sends it and the server
    never calls this: it is the twin of the app's rule, which the shared
    cases hold equal (tests/posts/test_rules.py)."""
    statuses = set(targets)
    if is_draft:
        status = PostStatus.DRAFT
    elif statuses == {TargetStatus.FAILED}:
        status = PostStatus.FAILED
    elif TargetStatus.FAILED in statuses:
        status = PostStatus.PARTIALLY_FAILED
    elif statuses & _IN_PROGRESS:
        status = PostStatus.PUBLISHING
    elif statuses and statuses <= _DONE:
        status = PostStatus.PUBLISHED
    else:
        status = PostStatus.SCHEDULED
    return status


def copy_for(copies: Iterable[Copy], platform: Platform) -> Copy | None:
    """The post's override for this platform, as Post.copyFor in Dart."""
    return next((c for c in copies if c.platform == platform), None)


def caption_for(caption: str, copies: Iterable[Copy], platform: Platform) -> str:
    """The text this platform gets: its override, or the shared caption."""
    copy = copy_for(copies, platform)
    return caption if copy is None or copy.text is None else copy.text


def title_of(title: str, caption: str) -> str:
    """The name lists show, as Post.title in Dart: the post's title when set,
    otherwise the first line of the caption. Creator data, not app text."""
    return title.strip() or caption.split("\n", 1)[0].strip()


def _ms(duration: dt.timedelta) -> int:
    return duration // dt.timedelta(milliseconds=1)
