import datetime as dt

import pytest

from pushit.accounts.choices import AccountHealth
from pushit.billing.choices import PlanTier
from pushit.billing.plans import plan_for
from pushit.core.choices import Platform
from pushit.platforms.choices import TikTokPrivacy
from pushit.posts.choices import PostStatus, ScheduleProblem, TargetStatus
from pushit.posts.content import Copy
from pushit.posts.rules import (
    Schedule,
    can_reschedule,
    check_edited_caption,
    check_platforms,
    check_schedule,
    derive_post_status,
    title_of,
)
from tests.contract import case_file, issue_json
from tests.dart_enums import dart_enum_names


def cases(name: str) -> dict:
    """Arguments of parametrize: one test per shared case, named after it."""
    return {
        "argnames": "case",
        "argvalues": case_file(f"{name}.json")["cases"],
        "ids": lambda case: case["name"],
    }


def schedule_of(case: dict) -> Schedule:
    per_platform = case["schedule"].get("per_platform", {})
    return Schedule(
        same_time=time_of(case["schedule"].get("same_time")),
        per_platform={
            Platform(name): time_of(value) for name, value in per_platform.items()
        },
    )


def copies_of(case: dict) -> list[Copy]:
    return [
        Copy(Platform(copy["platform"]), title=None, text=copy["text"])
        for copy in case.get("copies", [])
    ]


def time_of(value: str | None) -> dt.datetime | None:
    return None if value is None else dt.datetime.fromisoformat(value)


@pytest.mark.parametrize(
    ("choices", "dart_file"),
    [(TargetStatus, "target_status.dart"), (PostStatus, "post_status.dart")],
)
def test_choices_match_the_app_enums(choices: type, dart_file: str) -> None:
    assert choices.values == dart_enum_names(dart_file)


@pytest.mark.parametrize(**cases("platform_check"))
def test_platform_check(case: dict) -> None:
    video, privacy = case["video"], case["tiktok_privacy"]

    issues = check_platforms(
        [Platform(name) for name in case["platforms"]],
        caption=case.get("caption", ""),
        copies=copies_of(case),
        size_bytes=video and video["size_bytes"],
        duration=video and dt.timedelta(milliseconds=video["duration_ms"]),
        tiktok_privacy=privacy and TikTokPrivacy(privacy),
        health_by_platform={
            Platform(account["platform"]): AccountHealth(account["health"])
            for account in case["accounts"]
        },
        plan=plan_for(PlanTier(case["plan"])),
    )

    assert [issue_json(issue) for issue in issues] == case["issues"]


@pytest.mark.parametrize(**cases("edited_caption"))
def test_edited_caption(case: dict) -> None:
    issues = check_edited_caption(
        case["caption"],
        copies=copies_of(case),
        targets={
            Platform(target["platform"]): TargetStatus(target["status"])
            for target in case["targets"]
        },
    )

    assert {issue.type for issue in issues} <= {"captionTooLong"}
    assert [{"platform": issue.platform, **issue.details} for issue in issues] == case[
        "issues"
    ]


@pytest.mark.parametrize(**cases("schedule_check"))
def test_schedule_check(case: dict) -> None:
    problem = check_schedule(
        schedule_of(case),
        platforms=[Platform(name) for name in case["platforms"]],
        now=dt.datetime.fromisoformat(case["now"]),
    )

    assert problem == (case["problem"] and ScheduleProblem(case["problem"]))


@pytest.mark.parametrize(**cases("reschedule_check"))
def test_reschedule_check(case: dict) -> None:
    targets = [TargetStatus(name) for name in case["targets"]]

    allowed = can_reschedule(targets, is_draft=case["is_draft"])

    assert allowed is case["can_reschedule"]


@pytest.mark.parametrize(**cases("post_status"))
def test_post_status(case: dict) -> None:
    targets = [TargetStatus(name) for name in case["targets"]]

    assert derive_post_status(targets, is_draft=case["is_draft"]) == case["status"]


@pytest.mark.parametrize(
    ("title", "caption", "name"),
    [
        (" Tour ", "First line\nSecond", "Tour"),
        ("", " First line \nSecond", "First line"),
        ("   ", "Only line", "Only line"),
    ],
)
def test_a_post_is_named_by_its_title_or_its_first_line(
    title: str, caption: str, name: str
) -> None:
    assert title_of(title, caption) == name
