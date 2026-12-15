"""Following, editing and deleting a video that is on YouTube."""

from collections.abc import Callable
from typing import Any

import pytest
import requests

from pushit.platforms.adapter import (
    Credentials,
    PlatformError,
    RemotePost,
    RemoteStats,
)
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.youtube import YoutubeAdapter
from tests.platforms.fake_google import API, FakeGoogle, answer, refusal

SIGNED_IN = Credentials("old-access", "refresh-1", None)
VIDEOS = f"{API}/videos"


@pytest.fixture(autouse=True)
def _keys(settings: Any) -> None:
    settings.YOUTUBE_CLIENT_ID = "client"
    settings.YOUTUBE_CLIENT_SECRET = "secret"


@pytest.fixture
def google() -> FakeGoogle:
    fake = FakeGoogle()
    fake.videos["v1"] = {
        "id": "v1",
        "snippet": {
            "title": "Tour",
            "description": "Part 2",
            "categoryId": "10",
            "tags": ["studio"],
            "defaultLanguage": "fr",
            # Read only: YouTube ignores or refuses it in an update.
            "channelTitle": "Lyes makes",
        },
        "status": {"uploadStatus": "processed"},
        "statistics": {"viewCount": "1204", "likeCount": "88", "commentCount": "7"},
    }
    return fake


@pytest.fixture
def youtube(google: FakeGoogle) -> YoutubeAdapter:
    return YoutubeAdapter(http=google)


def reason_of(call: Callable[[], object]) -> TargetFailureReason:
    with pytest.raises(PlatformError) as raised:
        call()
    return raised.value.reason


class TestStatus:
    def test_a_processed_video_is_published_with_its_link(
        self, youtube: YoutubeAdapter
    ) -> None:
        assert youtube.status(SIGNED_IN, "v1") == RemotePost(
            "v1", RemoteStatus.PUBLISHED, "https://www.youtube.com/shorts/v1"
        )

    @pytest.mark.parametrize(
        ("state", "status"),
        [
            ("uploaded", RemoteStatus.PROCESSING),
            # Never watchable: publishing fails the target as rejected.
            ("failed", RemoteStatus.REMOVED),
            ("rejected", RemoteStatus.REMOVED),
            ("deleted", RemoteStatus.REMOVED),
        ],
    )
    def test_any_other_state_has_no_link(
        self,
        youtube: YoutubeAdapter,
        google: FakeGoogle,
        state: str,
        status: RemoteStatus,
    ) -> None:
        google.videos["v1"]["status"]["uploadStatus"] = state

        assert youtube.status(SIGNED_IN, "v1") == RemotePost("v1", status)

    def test_a_video_youtube_no_longer_has_is_removed(
        self, youtube: YoutubeAdapter
    ) -> None:
        assert youtube.status(SIGNED_IN, "gone") == RemotePost(
            "gone", RemoteStatus.REMOVED
        )


class TestStats:
    def test_gives_the_counts_as_numbers(self, youtube: YoutubeAdapter) -> None:
        assert youtube.stats(SIGNED_IN, "v1") == RemoteStats(
            views=1204, likes=88, comments=7
        )

    def test_hidden_counts_are_zero(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        google.videos["v1"]["statistics"] = {"viewCount": "3"}

        assert youtube.stats(SIGNED_IN, "v1") == RemoteStats(
            views=3, likes=0, comments=0
        )

    def test_a_video_that_is_gone_has_none(self, youtube: YoutubeAdapter) -> None:
        assert (
            reason_of(lambda: youtube.stats(SIGNED_IN, "gone"))
            == TargetFailureReason.REJECTED_BY_PLATFORM
        )


class TestEdit:
    def test_changes_only_what_was_sent(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        """An update replaces the whole snippet: the rest is sent back."""
        youtube.edit(SIGNED_IN, "v1", title="New <tour>", caption=None)

        assert google.videos["v1"]["snippet"] == {
            "title": "New \u2039tour\u203a",
            "description": "Part 2",
            "categoryId": "10",
            "tags": ["studio"],
            "defaultLanguage": "fr",
        }

    def test_changes_the_description(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        youtube.edit(SIGNED_IN, "v1", title=None, caption="")

        snippet = google.videos["v1"]["snippet"]
        assert (snippet["title"], snippet["description"]) == ("Tour", "")

    def test_a_video_that_is_gone_is_refused(self, youtube: YoutubeAdapter) -> None:
        assert (
            reason_of(
                lambda: youtube.edit(SIGNED_IN, "gone", title="New", caption=None)
            )
            == TargetFailureReason.REJECTED_BY_PLATFORM
        )


class TestDelete:
    def test_the_video_leaves_youtube(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        youtube.delete(SIGNED_IN, "v1")

        assert google.videos == {}

    def test_one_already_gone_is_deleted(self, youtube: YoutubeAdapter) -> None:
        youtube.delete(SIGNED_IN, "gone")


@pytest.mark.parametrize(
    ("failure", "reason"),
    [
        (requests.ConnectionError(), TargetFailureReason.NETWORK),
        (answer(500, b"<html>"), TargetFailureReason.NETWORK),
        (refusal(429, "rateLimitExceeded"), TargetFailureReason.NETWORK),
        (refusal(403, "rateLimitExceeded"), TargetFailureReason.NETWORK),
        (refusal(403, "userRateLimitExceeded"), TargetFailureReason.NETWORK),
        # pushIt's own daily share: trying again in a minute changes nothing.
        (refusal(403, "quotaExceeded"), TargetFailureReason.UNKNOWN),
        (refusal(403, "accessNotConfigured"), TargetFailureReason.UNKNOWN),
        (refusal(401, "authError"), TargetFailureReason.SIGN_IN_EXPIRED),
        (refusal(403, "forbidden"), TargetFailureReason.REJECTED_BY_PLATFORM),
        (answer(400, b"<html>"), TargetFailureReason.REJECTED_BY_PLATFORM),
        (answer(403, {"error": "odd"}), TargetFailureReason.REJECTED_BY_PLATFORM),
    ],
)
@pytest.mark.parametrize("call", ["status", "stats", "edit", "delete"])
def test_why_youtube_refused(
    youtube: YoutubeAdapter,
    google: FakeGoogle,
    call: str,
    failure: Any,
    reason: TargetFailureReason,
) -> None:
    if isinstance(failure, requests.Response):
        # The parameters outlive one test; an answer's body is read once.
        body = failure.content
        failure = answer(failure.status_code, body)
    calls = {
        "status": ("GET", lambda: youtube.status(SIGNED_IN, "v1")),
        "stats": ("GET", lambda: youtube.stats(SIGNED_IN, "v1")),
        "edit": (
            "PUT",
            lambda: youtube.edit(SIGNED_IN, "v1", title="New", caption=None),
        ),
        "delete": ("DELETE", lambda: youtube.delete(SIGNED_IN, "v1")),
    }
    method, ask = calls[call]
    google.fail(method, VIDEOS, failure)

    assert reason_of(ask) == reason


def test_the_error_names_youtube_s_own_reason(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    """What the log shows when a creator asks why."""
    google.fail("GET", VIDEOS, refusal(403, "quotaExceeded"))

    with pytest.raises(PlatformError, match="403 quotaExceeded"):
        youtube.status(SIGNED_IN, "v1")
