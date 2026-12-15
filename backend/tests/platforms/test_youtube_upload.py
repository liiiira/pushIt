"""Uploading to YouTube, and finding an upload whose answer was lost."""

from typing import Any

import pytest
import requests

from pushit.platforms import youtube as module
from pushit.platforms.adapter import (
    Credentials,
    PlatformError,
    PublishRequest,
    RemotePost,
)
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.youtube import YoutubeAdapter
from tests.platforms.fake_google import (
    API,
    TOKEN,
    UPLOAD,
    VIDEO_URL,
    FakeGoogle,
    answer,
    refusal,
)

SIGNED_IN = Credentials("old-access", "refresh-1", None)
LOST = requests.ReadTimeout("no answer")


@pytest.fixture(autouse=True)
def _set_up(settings: Any, monkeypatch: pytest.MonkeyPatch) -> None:
    settings.YOUTUBE_CLIENT_ID = "client"
    settings.YOUTUBE_CLIENT_SECRET = "secret"
    # The fake's ten bytes go in three chunks: 4, 4 and 2.
    monkeypatch.setattr(module, "_CHUNK", 4)


@pytest.fixture
def google() -> FakeGoogle:
    return FakeGoogle()


@pytest.fixture
def youtube(google: FakeGoogle) -> YoutubeAdapter:
    return YoutubeAdapter(http=google)


def request(**changes: Any) -> PublishRequest:
    fields = {
        "reference": "target-1",
        "video_url": VIDEO_URL,
        "title": "Studio tour",
        "caption": "Part 2\n#studio",
    }
    return PublishRequest(**fields | changes)


def failure_of(call: Any) -> TargetFailureReason:
    with pytest.raises(PlatformError) as raised:
        call()
    assert VIDEO_URL not in str(raised.value)
    assert "upload_id" not in str(raised.value)
    return raised.value.reason


def test_uploads_the_whole_video_with_its_text(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    post = youtube.publish(SIGNED_IN, request())

    assert post == RemotePost("video-1", RemoteStatus.PROCESSING)
    [upload] = google.uploads.values()
    assert upload.received == google.video
    assert upload.body == {
        "snippet": {"title": "Studio tour", "description": "Part 2\n#studio"},
        "status": {"privacyStatus": "private"},
    }
    assert len(google.calls_to("PUT", UPLOAD)) == 3


def test_the_server_decides_who_sees_it(
    youtube: YoutubeAdapter, google: FakeGoogle, settings: Any
) -> None:
    settings.YOUTUBE_PRIVACY = "unlisted"

    youtube.publish(SIGNED_IN, request())

    assert google.videos["video-1"]["status"]["privacyStatus"] == "unlisted"


@pytest.mark.parametrize(
    ("title", "caption", "sent_title", "sent_description"),
    [
        # YouTube refuses both signs, in either text.
        ("I <3 this", "a > b", "I \u20393 this", "a \u203a b"),
        ("t" * 101, "d" * 5001, "t" * 100, "d" * 5000),
        ("", "", "Untitled", ""),
        (None, "x", "Untitled", "x"),
        ("  \n ", "x", "Untitled", "x"),
    ],
)
def test_the_text_fits_youtube_s_rules(
    youtube: YoutubeAdapter,
    google: FakeGoogle,
    title: str | None,
    caption: str,
    sent_title: str,
    sent_description: str,
) -> None:
    youtube.publish(SIGNED_IN, request(title=title, caption=caption))

    [upload] = google.uploads.values()
    assert upload.body["snippet"] == {
        "title": sent_title,
        "description": sent_description,
    }


def test_the_video_is_streamed_never_read_whole(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    youtube.publish(SIGNED_IN, request())

    [asked] = google.calls_to("GET", VIDEO_URL)
    assert asked["stream"] is True


@pytest.mark.parametrize(
    ("method", "url", "failure", "reason"),
    [
        ("GET", VIDEO_URL, LOST, TargetFailureReason.NETWORK),
        ("GET", VIDEO_URL, answer(503), TargetFailureReason.NETWORK),
        # Our storage lost the video, or refuses our link: not the platform.
        ("GET", VIDEO_URL, answer(404), TargetFailureReason.UNKNOWN),
        ("GET", VIDEO_URL, answer(200, b"abc"), TargetFailureReason.UNKNOWN),
        ("POST", UPLOAD, LOST, TargetFailureReason.NETWORK),
        (
            "POST",
            UPLOAD,
            refusal(400, "uploadLimitExceeded"),
            TargetFailureReason.REJECTED_BY_PLATFORM,
        ),
        ("POST", UPLOAD, answer(200), TargetFailureReason.UNKNOWN),
        ("PUT", UPLOAD, LOST, TargetFailureReason.NETWORK),
        ("PUT", UPLOAD, answer(503), TargetFailureReason.NETWORK),
        (
            "PUT",
            UPLOAD,
            refusal(400, "invalidVideo"),
            TargetFailureReason.REJECTED_BY_PLATFORM,
        ),
        # It kept less than was sent: the next attempt starts again.
        (
            "PUT",
            UPLOAD,
            answer(308, headers={"Range": "bytes=0-1"}),
            TargetFailureReason.NETWORK,
        ),
        ("PUT", UPLOAD, answer(200), TargetFailureReason.UNKNOWN),
    ],
)
def test_why_an_upload_failed(
    youtube: YoutubeAdapter,
    google: FakeGoogle,
    method: str,
    url: str,
    failure: Any,
    reason: TargetFailureReason,
) -> None:
    google.fail(method, url, failure)

    assert failure_of(lambda: youtube.publish(SIGNED_IN, request())) == reason
    assert google.finished == []


def test_a_video_that_stops_half_way_is_tried_again(
    youtube: YoutubeAdapter, google: FakeGoogle
) -> None:
    short = answer(200, b"01234567", {"Content-Length": "10"})
    google.fail("GET", VIDEO_URL, short)

    reason = failure_of(lambda: youtube.publish(SIGNED_IN, request()))

    assert reason == TargetFailureReason.NETWORK
    assert google.finished == []


class TestGoingOn:
    """A later attempt goes on with the upload an earlier one opened: YouTube
    lists its video from then on, so a second upload is a second video."""

    def cut_after(self, chunks: int, youtube: YoutubeAdapter, google: Any) -> None:
        google.fail("PUT", UPLOAD, LOST, skip=chunks)
        reason = failure_of(lambda: youtube.publish(SIGNED_IN, request()))
        assert reason == TargetFailureReason.NETWORK
        google.calls.clear()

    @pytest.mark.parametrize(("chunks", "asked"), [(1, "bytes=4-"), (2, "bytes=8-")])
    def test_sends_only_the_rest(
        self, youtube: YoutubeAdapter, google: FakeGoogle, chunks: int, asked: str
    ) -> None:
        self.cut_after(chunks, youtube, google)

        post = youtube.publish(SIGNED_IN, request())

        assert post == RemotePost("video-1", RemoteStatus.PROCESSING)
        assert list(google.videos) == google.finished == ["video-1"]
        [upload] = google.uploads.values()
        assert upload.received == google.video
        [read] = google.calls_to("GET", VIDEO_URL)
        assert read["headers"] == {"Range": asked}

    def test_sends_it_all_when_nothing_arrived(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        self.cut_after(0, youtube, google)

        youtube.publish(SIGNED_IN, request())

        assert list(google.videos) == google.finished == ["video-1"]
        assert len(google.uploads) == 1

    def test_one_that_just_finished_is_not_sent_again(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        """For some two seconds after the last byte, YouTube says it has
        nothing yet: exists() then finds no video, but publish() does."""
        google.fail("PUT", UPLOAD, LOST, after_it_worked=True, skip=2)
        failure_of(lambda: youtube.publish(SIGNED_IN, request()))
        google.fail("PUT", UPLOAD, answer(308))

        assert youtube.exists(SIGNED_IN, request()) is None
        post = youtube.publish(SIGNED_IN, request())

        assert post == RemotePost("video-1", RemoteStatus.PROCESSING)
        assert list(google.videos) == ["video-1"]

    def test_waits_for_one_youtube_has_whole_but_has_not_finished(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        self.cut_after(1, youtube, google)
        google.fail("PUT", UPLOAD, answer(308, headers={"Range": "bytes=0-9"}))

        reason = failure_of(lambda: youtube.publish(SIGNED_IN, request()))

        assert reason == TargetFailureReason.NETWORK
        assert len(google.uploads) == 1

    @pytest.mark.parametrize("failure", [LOST, answer(503)])
    def test_no_answer_never_starts_a_second_upload(
        self, youtube: YoutubeAdapter, google: FakeGoogle, failure: Any
    ) -> None:
        self.cut_after(1, youtube, google)
        google.fail("PUT", UPLOAD, failure)

        reason = failure_of(lambda: youtube.publish(SIGNED_IN, request()))

        assert reason == TargetFailureReason.NETWORK
        assert len(google.uploads) == 1

    # 499 is what YouTube answered for an upload that was cancelled.
    @pytest.mark.parametrize("gone", [answer(404), answer(410), answer(499)])
    def test_starts_again_once_youtube_dropped_the_upload(
        self, youtube: YoutubeAdapter, google: FakeGoogle, gone: Any
    ) -> None:
        self.cut_after(1, youtube, google)
        google.fail("PUT", UPLOAD, gone)

        post = youtube.publish(SIGNED_IN, request())

        assert google.finished == [post.post_id] == ["video-2"]

    @pytest.mark.parametrize("state", ["failed", "rejected", "deleted"])
    def test_starts_again_when_youtube_gave_up_on_the_video(
        self, youtube: YoutubeAdapter, google: FakeGoogle, state: str
    ) -> None:
        youtube.publish(SIGNED_IN, request())
        google.videos["video-1"]["status"]["uploadStatus"] = state

        post = youtube.publish(SIGNED_IN, request())

        assert post.post_id == "video-2"

    def test_takes_the_text_edited_in_between(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        """The upload began with the old text."""
        self.cut_after(1, youtube, google)

        youtube.publish(SIGNED_IN, request(title="New title", caption="New text"))

        snippet = google.videos["video-1"]["snippet"]
        assert (snippet["title"], snippet["description"]) == ("New title", "New text")

    def test_a_storage_that_ignores_the_range_is_refused(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        """The start of the video would land in its middle."""
        self.cut_after(1, youtube, google)
        google.fail(
            "GET", VIDEO_URL, answer(200, google.video, {"Content-Length": "10"})
        )

        reason = failure_of(lambda: youtube.publish(SIGNED_IN, request()))

        assert reason == TargetFailureReason.UNKNOWN
        assert google.finished == []


class TestExists:
    def lose_the_answer(self, youtube: YoutubeAdapter, google: FakeGoogle) -> None:
        """YouTube has the whole video, but its last answer never came."""
        google.fail("PUT", UPLOAD, LOST, after_it_worked=True, skip=2)
        assert (
            failure_of(lambda: youtube.publish(SIGNED_IN, request()))
            == TargetFailureReason.NETWORK
        )
        assert list(google.videos) == ["video-1"]

    def test_finds_the_video_whose_answer_was_lost(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        self.lose_the_answer(youtube, google)

        found = youtube.exists(SIGNED_IN, request())

        assert found == RemotePost("video-1", RemoteStatus.PROCESSING)

    def test_a_video_youtube_does_not_list_yet_still_counts(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        """A second post is worse than waiting."""
        self.lose_the_answer(youtube, google)
        google.fail("GET", f"{API}/videos", answer(200, {"items": []}))

        found = youtube.exists(SIGNED_IN, request())

        assert found == RemotePost("video-1", RemoteStatus.PROCESSING)

    @pytest.mark.parametrize("state", ["failed", "rejected", "deleted"])
    def test_a_video_youtube_gave_up_on_does_not_block_a_retry(
        self, youtube: YoutubeAdapter, google: FakeGoogle, state: str
    ) -> None:
        youtube.publish(SIGNED_IN, request())
        google.videos["video-1"]["status"]["uploadStatus"] = state

        assert youtube.exists(SIGNED_IN, request()) is None

    def test_nothing_was_ever_sent(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        assert youtube.exists(SIGNED_IN, request()) is None
        assert google.calls == []

    def test_an_upload_cut_short_is_no_post_yet(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        google.fail("PUT", UPLOAD, LOST, skip=1)
        failure_of(lambda: youtube.publish(SIGNED_IN, request()))

        assert youtube.exists(SIGNED_IN, request()) is None

    @pytest.mark.parametrize(
        "gone", [answer(404), answer(410), answer(499), refusal(400, "invalidVideo")]
    )
    def test_a_session_that_ended_or_was_refused_made_no_video(
        self, youtube: YoutubeAdapter, google: FakeGoogle, gone: Any
    ) -> None:
        youtube.publish(SIGNED_IN, request())
        google.fail("PUT", UPLOAD, gone)

        assert youtube.exists(SIGNED_IN, request()) is None

    @pytest.mark.parametrize("failure", [LOST, answer(503)])
    def test_no_answer_is_not_a_no(
        self, youtube: YoutubeAdapter, google: FakeGoogle, failure: Any
    ) -> None:
        youtube.publish(SIGNED_IN, request())
        google.fail("PUT", UPLOAD, failure)

        reason = failure_of(lambda: youtube.exists(SIGNED_IN, request()))

        assert reason == TargetFailureReason.NETWORK

    def test_an_ended_sign_in_is_not_a_no(
        self, youtube: YoutubeAdapter, google: FakeGoogle
    ) -> None:
        youtube.publish(SIGNED_IN, request())
        google.fail("POST", TOKEN, answer(400, {"error": "invalid_grant"}))

        reason = failure_of(lambda: youtube.exists(SIGNED_IN, request()))

        assert reason == TargetFailureReason.SIGN_IN_EXPIRED

    def test_each_reference_has_its_own_upload(self, youtube: YoutubeAdapter) -> None:
        youtube.publish(SIGNED_IN, request())

        assert youtube.exists(SIGNED_IN, request(reference="target-2")) is None
