"""Copy and TikTokSettings: what a post keeps as JSON, typed (docs/API.md §4.6)."""

import pytest

from pushit.core.choices import Platform
from pushit.platforms.choices import TikTokPrivacy
from pushit.posts.content import Copy, TikTokSettings

COPY = {"platform": "youtube", "title": "Tour", "text": "For YouTube"}
TIKTOK = {
    "privacy": "everyone",
    "allow_comments": True,
    "allow_duet": False,
    "allow_stitch": True,
    "is_commercial": True,
    "your_brand": True,
    "branded_content": False,
}


def test_a_copy_reads_and_writes_the_same_json() -> None:
    copy = Copy.from_json(COPY)

    assert copy == Copy(Platform.YOUTUBE, "Tour", "For YouTube")
    assert type(copy.platform) is Platform
    assert copy.to_json() == COPY


@pytest.mark.parametrize(
    ("stored", "expected"),
    [
        ({"platform": "x", "text": "Hi"}, Copy(Platform.X, None, "Hi")),
        ({"platform": "x", "title": "T"}, Copy(Platform.X, "T", None)),
    ],
    ids=["no title", "no text"],
)
def test_a_copy_without_a_key_still_reads(stored: dict, expected: Copy) -> None:
    assert Copy.from_json(stored) == expected


def test_tiktok_settings_read_and_write_the_same_json() -> None:
    settings = TikTokSettings.from_json(TIKTOK)

    assert settings == TikTokSettings(
        TikTokPrivacy.EVERYONE, True, False, True, True, your_brand=True
    )
    assert type(settings.privacy) is TikTokPrivacy
    assert settings.to_json() == TIKTOK


def test_tiktok_settings_without_choices_read_as_none_and_off() -> None:
    assert TikTokSettings.from_json({}) == TikTokSettings(None)
    assert TikTokSettings.from_json({"privacy": None}).to_json() == {
        "privacy": None,
        "allow_comments": False,
        "allow_duet": False,
        "allow_stitch": False,
        "is_commercial": False,
        "your_brand": False,
        "branded_content": False,
    }
