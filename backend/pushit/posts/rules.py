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
from pushit.platforms.limits import max_caption_length_for, max_duration_for
from pushit.posts.choices import PostStatus, ScheduleProblem, TargetStatus
from pushit.posts.content import Copy, TikTokSettings

_IN_PROGRESS = {
    TargetStatus.UPLOADING,
    TargetStatus.PROCESSING,
    TargetStatus.AWAITING_USER,
}
_DONE = {TargetStatus.PUBLISHED, TargetStatus.REMOVED}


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
    tiktok: TikTokSettings,
    health_by_platform: Mapping[Platform, AccountHealth],
    plan: Plan,
) -> list[PlatformIssue]:
    """The platform check (D8). An empty list means ready.

    Issues come in a stable order: the file size, then each selected platform in
    Platform order (connection, TikTok privacy, TikTok commercial kind, duration,
    caption, plan).
    """
    issues = []
    if size_bytes is not None and size_bytes > MAX_VIDEO_SIZE_BYTES:
        sizes = {"limit_bytes": MAX_VIDEO_SIZE_BYTES, "actual_bytes": size_bytes}
        issues.append(PlatformIssue("fileTooLarge", details=sizes))
    for platform in in_platform_order(set(platforms)):
        health = health_by_platform.get(platform, AccountHealth.EXPIRED)
        if health == AccountHealth.EXPIRED:
            issues.append(PlatformIssue("notConnected", platform))
        if platform == Platform.TIKTOK:
            issues.extend(_tiktok_issues(tiktok))
        limit = max_duration_for(platform)
        if duration is not None and duration > limit:
            times = {"limit_ms": _ms(limit), "actual_ms": _ms(duration)}
            issues.append(PlatformIssue("durationTooLong", platform, times))
        length = len(caption_for(caption, copies, platform))
        max_length = max_caption_length_for(platform)
        if length > max_length:
            lengths = {"limit": max_length, "actual": length}
            issues.append(PlatformIssue("captionTooLong", platform, lengths))
        if capability_of(platform).requires_paid_plan and not plan.has_x:
            issues.append(PlatformIssue("paidPlanRequired", platform))
    return issues


def _tiktok_issues(tiktok: TikTokSettings) -> list[PlatformIssue]:
    """TikTok asks for a privacy, and for a kind when the content is commercial."""
    issues = []
    if tiktok.privacy is None:
        issues.append(PlatformIssue("privacyNotChosen"))
    if tiktok.is_commercial and not (tiktok.your_brand or tiktok.branded_content):
        issues.append(PlatformIssue("commercialKindNotChosen"))
    return issues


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
