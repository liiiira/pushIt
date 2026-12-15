"""Publishing a reel: a container nobody sees takes the video, then becomes
the post. And what follows: its link, its numbers, its deletion."""

import datetime as dt
from typing import Any

import pytest
import requests

from pushit.platforms.adapter import (
    Credentials,
    NotPermittedError,
    PlatformError,
    PublishRequest,
    RemotePost,
    RemoteStats,
)
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from pushit.platforms.instagram import InstagramAdapter
from tests.platforms.fake_http import VIDEO_URL, answer
from tests.platforms.fake_meta import (
    ACCOUNT,
    GRAPH,
    PUBLISH,
    UPLOAD,
    FakeMeta,
    refusal,
)

SIGNED_IN = Credentials("system-user-1", None, None)
LOST = requests.ReadTimeout("no answer")
LIVE = RemotePost(
    "media-1", RemoteStatus.PUBLISHED, "https://www.instagram.com/reel/media-1/"
)
WAITING = RemotePost("container:container-1", RemoteStatus.PROCESSING)
OPEN = f"{GRAPH}/{ACCOUNT}/media"


@pytest.fixture
def meta() -> FakeMeta:
    return FakeMeta()


@pytest.fixture
def instagram(meta: FakeMeta) -> InstagramAdapter:
    return InstagramAdapter(http=meta)


def request(**changes: Any) -> PublishRequest:
    fields = {
        "reference": "target-1",
        "video_url": VIDEO_URL,
        "caption": "Part 2 #studio",
        "cover_at": dt.timedelta(seconds=3),
    }
    return PublishRequest(**fields | changes)


def failure_of(call: Any) -> TargetFailureReason:
    with pytest.raises(PlatformError) as raised:
        call()
    assert VIDEO_URL not in str(raised.value)
    assert "system-user" not in str(raised.value)
    return raised.value.reason


class TestPublish:
    def test_a_video_that_is_ready_goes_live_at_once(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        assert instagram.publish(SIGNED_IN, request()) == LIVE

        [container] = meta.containers.values()
        assert container.received == meta.video
        assert (container.caption, container.thumb_offset) == ("Part 2 #studio", "3000")

    def test_one_meta_still_prepares_is_processing(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.becomes = "IN_PROGRESS"

        assert instagram.publish(SIGNED_IN, request()) == WAITING
        assert meta.media == {}

    def test_one_meta_cannot_read_is_refused(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.becomes = "ERROR"

        post = instagram.publish(SIGNED_IN, request())

        assert post.status == RemoteStatus.REMOVED
        assert meta.media == {}

    def test_a_long_caption_is_cut(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        instagram.publish(SIGNED_IN, request(caption="x" * 2201))

        [container] = meta.containers.values()
        assert container.caption == "x" * 2200

    def test_the_video_is_streamed_never_read_whole(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        instagram.publish(SIGNED_IN, request())

        [asked] = meta.calls_to("GET", VIDEO_URL)
        assert asked["stream"] is True

    @pytest.mark.parametrize(
        ("method", "url", "failure", "reason"),
        [
            ("GET", VIDEO_URL, LOST, TargetFailureReason.NETWORK),
            ("GET", VIDEO_URL, answer(404), TargetFailureReason.UNKNOWN),
            ("POST", OPEN, LOST, TargetFailureReason.NETWORK),
            ("POST", OPEN, refusal(401, 190), TargetFailureReason.SIGN_IN_EXPIRED),
            (
                "POST",
                OPEN,
                refusal(400, 36004, 2207117),
                TargetFailureReason.REJECTED_BY_PLATFORM,
            ),
            ("POST", OPEN, answer(200), TargetFailureReason.UNKNOWN),
            ("POST", UPLOAD, LOST, TargetFailureReason.NETWORK),
            ("POST", UPLOAD, answer(500), TargetFailureReason.NETWORK),
            ("POST", UPLOAD, answer(400), TargetFailureReason.REJECTED_BY_PLATFORM),
            ("POST", PUBLISH, LOST, TargetFailureReason.NETWORK),
            # Meta's words for "later": too many calls, or its own trouble.
            ("POST", PUBLISH, refusal(400, 4), TargetFailureReason.NETWORK),
            ("POST", PUBLISH, refusal(400, 2), TargetFailureReason.NETWORK),
        ],
    )
    def test_why_it_failed(
        self,
        instagram: InstagramAdapter,
        meta: FakeMeta,
        method: str,
        url: str,
        failure: Any,
        reason: TargetFailureReason,
    ) -> None:
        meta.fail(method, url, failure)

        assert failure_of(lambda: instagram.publish(SIGNED_IN, request())) == reason
        assert meta.media == {}

    def test_an_account_pushit_lost_is_an_ended_sign_in(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        """The creator took it out of the portfolio pushIt was let into."""
        meta.accounts = []

        reason = failure_of(lambda: instagram.publish(SIGNED_IN, request()))

        assert reason == TargetFailureReason.SIGN_IN_EXPIRED


class TestTryingAgain:
    """Whatever is lost on the way, one post."""

    def try_twice(self, instagram: InstagramAdapter) -> RemotePost:
        """As the pipeline does."""
        assert (
            failure_of(lambda: instagram.publish(SIGNED_IN, request()))
            == TargetFailureReason.NETWORK
        )
        found = instagram.exists(SIGNED_IN, request())
        post = found or instagram.publish(SIGNED_IN, request())
        return instagram.status(SIGNED_IN, post.post_id)

    def test_goes_on_where_the_upload_stopped(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.cut_after = 2

        assert self.try_twice(instagram) == LIVE

        [container] = meta.containers.values()
        assert container.received == meta.video
        assert meta.calls_to("GET", VIDEO_URL)[1]["headers"] == {"Range": "bytes=6-"}

    def test_an_upload_whose_answer_was_lost(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.fail("POST", UPLOAD, LOST, after_it_worked=True)

        assert self.try_twice(instagram) == LIVE
        assert len(meta.calls_to("POST", UPLOAD)) == 1

    def test_a_publication_whose_answer_was_lost(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.fail("POST", PUBLISH, LOST, after_it_worked=True)

        assert self.try_twice(instagram) == LIVE
        assert list(meta.media) == ["media-1"]

    def test_a_link_whose_answer_was_lost(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.fail("GET", f"{GRAPH}/media-1", LOST)

        assert self.try_twice(instagram) == LIVE
        assert list(meta.media) == ["media-1"]

    @pytest.mark.parametrize("state", ["ERROR", "EXPIRED"])
    def test_starts_again_once_the_container_is_over(
        self, instagram: InstagramAdapter, meta: FakeMeta, state: str
    ) -> None:
        meta.cut_after = 1
        failure_of(lambda: instagram.publish(SIGNED_IN, request()))
        meta.containers["container-1"].status = state

        assert instagram.exists(SIGNED_IN, request()) is None
        assert instagram.publish(SIGNED_IN, request()) == LIVE
        assert len(meta.containers) == 2

    @pytest.mark.parametrize(
        "change", [{"caption": "New text"}, {"cover_at": dt.timedelta(seconds=5)}]
    )
    def test_starts_again_when_the_post_was_edited(
        self, instagram: InstagramAdapter, meta: FakeMeta, change: dict
    ) -> None:
        """A container keeps the text it was opened with, and one that was
        never published is never seen."""
        meta.cut_after = 1
        failure_of(lambda: instagram.publish(SIGNED_IN, request()))

        instagram.publish(SIGNED_IN, request(**change))

        assert len(meta.containers) == 2
        assert len(meta.media) == 1

    def test_no_answer_is_not_a_no(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.cut_after = 1
        failure_of(lambda: instagram.publish(SIGNED_IN, request()))
        meta.fail("GET", f"{GRAPH}/container-1", LOST)

        reason = failure_of(lambda: instagram.exists(SIGNED_IN, request()))

        assert reason == TargetFailureReason.NETWORK

    def test_nothing_was_ever_sent(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        assert instagram.exists(SIGNED_IN, request()) is None
        assert meta.calls == []


class TestStatus:
    def waiting(self, instagram: InstagramAdapter, meta: FakeMeta) -> None:
        meta.becomes = "IN_PROGRESS"
        assert instagram.publish(SIGNED_IN, request()) == WAITING

    def test_publishes_the_container_once_it_is_ready(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        self.waiting(instagram, meta)
        assert instagram.status(SIGNED_IN, WAITING.post_id) == WAITING
        meta.containers["container-1"].status = "FINISHED"

        assert instagram.status(SIGNED_IN, WAITING.post_id) == LIVE

    def test_two_checks_at_once_publish_once(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        """A publication takes some ten seconds: another check may come."""
        self.waiting(instagram, meta)
        meta.containers["container-1"].status = "FINISHED"
        publish = meta._publish
        seen = []

        def slow(container_id: str) -> requests.Response:
            if not seen:
                seen.append(instagram.status(SIGNED_IN, WAITING.post_id))
            return publish(container_id)

        meta._publish = slow

        assert instagram.status(SIGNED_IN, WAITING.post_id) == LIVE
        assert seen == [WAITING]

    @pytest.mark.parametrize("state", ["ERROR", "EXPIRED"])
    def test_a_container_that_failed_is_no_post(
        self, instagram: InstagramAdapter, meta: FakeMeta, state: str
    ) -> None:
        self.waiting(instagram, meta)
        meta.containers["container-1"].status = state

        post = instagram.status(SIGNED_IN, WAITING.post_id)

        assert post.status == RemoteStatus.REMOVED

    def test_a_post_that_is_there(self, instagram: InstagramAdapter) -> None:
        instagram.publish(SIGNED_IN, request())

        assert instagram.status(SIGNED_IN, "media-1") == LIVE

    def test_a_post_deleted_on_instagram(self, instagram: InstagramAdapter) -> None:
        post = instagram.status(SIGNED_IN, "media-9")

        assert post == RemotePost("media-9", RemoteStatus.REMOVED)

    def test_a_post_on_an_account_pushit_lost_is_not_gone(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        """Meta words both the same."""
        meta.accounts = []

        reason = failure_of(lambda: instagram.status(SIGNED_IN, "media-9"))

        assert reason == TargetFailureReason.SIGN_IN_EXPIRED


class TestStats:
    def test_counts(self, instagram: InstagramAdapter, meta: FakeMeta) -> None:
        instagram.publish(SIGNED_IN, request())
        meta.media["media-1"] |= {
            "like_count": 7,
            "comments_count": 2,
            "insights": {"data": [{"name": "views", "values": [{"value": 90}]}]},
        }

        assert instagram.stats(SIGNED_IN, "media-1") == RemoteStats(90, 7, 2)

    def test_what_meta_leaves_out_is_nought(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        """The creator may hide the likes, and new posts have no views yet."""
        meta.media["media-1"] = {"id": "media-1", "insights": {"data": []}}

        assert instagram.stats(SIGNED_IN, "media-1") == RemoteStats(0, 0, 0)


class TestDelete:
    def test_takes_the_post_down(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        instagram.publish(SIGNED_IN, request())

        instagram.delete(SIGNED_IN, "media-1")

        assert meta.media == {}

    def test_one_already_gone_is_fine(self, instagram: InstagramAdapter) -> None:
        instagram.delete(SIGNED_IN, "media-9")

    def test_a_container_is_never_published_after(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        """The creator deleted the post while Meta prepared it."""
        meta.becomes = "IN_PROGRESS"
        instagram.publish(SIGNED_IN, request())

        instagram.delete(SIGNED_IN, WAITING.post_id)

        meta.containers["container-1"].status = "FINISHED"
        post = instagram.status(SIGNED_IN, WAITING.post_id)
        assert post.status == RemoteStatus.REMOVED
        assert meta.media == {}

    def test_one_published_meanwhile_is_taken_down(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        instagram.publish(SIGNED_IN, request())

        instagram.delete(SIGNED_IN, WAITING.post_id)

        assert meta.media == {}

    def test_one_deleted_during_its_publication_is_taken_down(
        self, instagram: InstagramAdapter, meta: FakeMeta
    ) -> None:
        meta.becomes = "IN_PROGRESS"
        instagram.publish(SIGNED_IN, request())
        meta.containers["container-1"].status = "FINISHED"
        publish = meta._publish

        def deleted_meanwhile(container_id: str) -> requests.Response:
            meta._publish = publish
            instagram.delete(SIGNED_IN, WAITING.post_id)
            return publish(container_id)

        meta._publish = deleted_meanwhile

        post = instagram.status(SIGNED_IN, WAITING.post_id)

        assert post.status == RemoteStatus.REMOVED
        assert meta.media == {}

    @pytest.mark.parametrize("code", [10, 200])
    def test_without_the_permission_the_creator_must(
        self, instagram: InstagramAdapter, meta: FakeMeta, code: int
    ) -> None:
        instagram.publish(SIGNED_IN, request())
        meta.fail("DELETE", f"{GRAPH}/media-1", refusal(400, code))

        with pytest.raises(NotPermittedError):
            instagram.delete(SIGNED_IN, "media-1")


def test_a_published_caption_cannot_be_edited(instagram: InstagramAdapter) -> None:
    reason = failure_of(
        lambda: instagram.edit(SIGNED_IN, "media-1", title=None, caption="New")
    )

    assert reason == TargetFailureReason.REJECTED_BY_PLATFORM
