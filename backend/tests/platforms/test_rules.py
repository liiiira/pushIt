import datetime as dt

import pytest

from pushit.core.choices import Platform
from pushit.core.limits import MAX_VIDEO_SIZE_BYTES
from pushit.platforms.capabilities import capability_of
from pushit.platforms.choices import DeleteMethod, TargetFailureReason, TikTokPrivacy
from pushit.platforms.limits import (
    caption_length,
    max_caption_length_for,
    max_duration_for,
)
from tests.contract import capability_json, case_file
from tests.dart_enums import dart_enum_names

CAPABILITIES = case_file("capabilities.json")["cases"]
LIMITS = case_file("video_limits.json")["cases"]
CAPTION_LIMITS = case_file("caption_limits.json")["cases"]


@pytest.mark.parametrize(
    ("choices", "dart_file"),
    [
        (DeleteMethod, "delete_method.dart"),
        (TargetFailureReason, "target_failure_reason.dart"),
        (TikTokPrivacy, "tiktok_privacy.dart"),
    ],
)
def test_choices_match_the_app_enums(choices: type, dart_file: str) -> None:
    assert choices.values == dart_enum_names(dart_file)


def test_the_shared_cases_cover_every_platform() -> None:
    assert [case["name"] for case in CAPABILITIES] == Platform.values
    assert [case["name"] for case in LIMITS] == Platform.values
    assert [case["name"] for case in CAPTION_LIMITS] == Platform.values


@pytest.mark.parametrize("case", CAPABILITIES, ids=lambda c: c["name"])
def test_capability(case: dict) -> None:
    assert capability_json(capability_of(Platform(case["name"]))) == case


@pytest.mark.parametrize("case", LIMITS, ids=lambda c: c["name"])
def test_video_limits(case: dict) -> None:
    assert case["max_size_bytes"] == MAX_VIDEO_SIZE_BYTES
    assert max_duration_for(Platform(case["name"])) == dt.timedelta(
        milliseconds=case["max_duration_ms"]
    )


@pytest.mark.parametrize("case", CAPTION_LIMITS, ids=lambda c: c["name"])
def test_caption_limits(case: dict) -> None:
    assert max_caption_length_for(Platform(case["name"])) == case["max_caption_length"]


def test_half_an_emoji_is_counted_not_an_error() -> None:
    """A cut-off reply of the caption writer can end with one."""
    assert caption_length("Studio \ud83d", Platform.TIKTOK) == 8
