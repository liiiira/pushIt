"""What a post keeps as JSON (docs/API.md §4.6), typed: its per-platform
copies and TikTok's settings. Only this module reads or writes that JSON.

Reading is as lenient as the code before it: a missing title or privacy is
None, a missing switch is off, and a missing text leaves the shared caption.
"""

from collections.abc import Mapping
from dataclasses import dataclass
from typing import Any, Self

from pushit.core.choices import Platform
from pushit.platforms.choices import TikTokPrivacy


@dataclass(frozen=True)
class Copy:
    """A platform's own title and text, as Post.copies in Dart."""

    platform: Platform
    title: str | None
    text: str | None

    @classmethod
    def from_json(cls, data: Mapping[str, Any]) -> Self:
        return cls(Platform(data["platform"]), data.get("title"), data.get("text"))

    def to_json(self) -> dict[str, Any]:
        return {"platform": self.platform.value, "title": self.title, "text": self.text}


@dataclass(frozen=True)
class TikTokSettings:
    """The composer's TikTok choices. No privacy yet: TikTok is not ready."""

    privacy: TikTokPrivacy | None
    allow_comments: bool = False
    allow_duet: bool = False
    allow_stitch: bool = False
    # The commercial content toggle, and the kinds TikTok asks for once it is on.
    is_commercial: bool = False
    your_brand: bool = False
    branded_content: bool = False

    @classmethod
    def from_json(cls, data: Mapping[str, Any]) -> Self:
        privacy = data.get("privacy")
        return cls(
            privacy=None if privacy is None else TikTokPrivacy(privacy),
            allow_comments=data.get("allow_comments", False),
            allow_duet=data.get("allow_duet", False),
            allow_stitch=data.get("allow_stitch", False),
            is_commercial=data.get("is_commercial", False),
            your_brand=data.get("your_brand", False),
            branded_content=data.get("branded_content", False),
        )

    def to_json(self) -> dict[str, Any]:
        return {
            "privacy": None if self.privacy is None else self.privacy.value,
            "allow_comments": self.allow_comments,
            "allow_duet": self.allow_duet,
            "allow_stitch": self.allow_stitch,
            "is_commercial": self.is_commercial,
            "your_brand": self.your_brand,
            "branded_content": self.branded_content,
        }
