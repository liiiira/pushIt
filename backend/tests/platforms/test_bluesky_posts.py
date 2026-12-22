"""Posting a video on Bluesky: the video service prepares it, then the post
is made with it. And what follows: its link, its numbers, its deletion."""

import datetime as dt
from typing import Any

import pytest
import requests

from pushit.platforms.adapter import (
    Credentials,
    PlatformError,
    PublishRequest,
    RemotePost,
    RemoteStats,
)
from pushit.platforms.bluesky import BlueskyAdapter
from pushit.platforms.choices import RemoteStatus, TargetFailureReason
from tests.platforms.fake_bluesky import (
    DID,
    ISSUED_AT,
    PDS,
    POST,
    REFRESH_LASTS,
    VIDEO,
    FakeBluesky,
    Job,
)
from tests.platforms.fake_http import VIDEO_URL, answer

NOW = dt.datetime.fromtimestamp(ISSUED_AT, dt.UTC)
LOST = requests.ReadTimeout("no answer")
UPLOAD = f"{VIDEO}/app.bsky.video.uploadVideo"
CREATE = f"{PDS}/com.atproto.repo.createRecord"

pytestmark = pytest.mark.usefixtures("frozen")


@pytest.fixture
def bluesky() -> FakeBluesky:
    return FakeBluesky()


@pytest.fixture
def adapter(bluesky: FakeBluesky) -> BlueskyAdapter:
    return BlueskyAdapter(http=bluesky)


@pytest.fixture
def credentials(bluesky: FakeBluesky) -> Credentials:
    made = bluesky.sign_in_tokens()
    return Credentials(
        made["accessJwt"],
        made["refreshJwt"],
        NOW + dt.timedelta(seconds=REFRESH_LASTS),
    )


def request(**changes: Any) -> PublishRequest:
    fields = {
        "reference": "target-1",
        "video_url": VIDEO_URL,
        "caption": "Part 2 #studio",
        "cover_at": dt.timedelta(seconds=3),
        "width": 1080,
        "height": 1920,
    }
    return PublishRequest(**fields | changes)


def rkey_of(post: RemotePost) -> str:
    prefix = f"at://{DID}/{POST}/"
    assert post.post_id.startswith(prefix), post.post_id
    return post.post_id.removeprefix(prefix)


def failure_of(call: Any) -> TargetFailureReason:
    with pytest.raises(PlatformError) as raised:
        call()
    assert "eyJ" not in str(raised.value), "no token in the message"
    return raised.value.reason


def test_publishes_the_video_with_its_caption(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request())

    rkey = rkey_of(post)
    assert post == RemotePost(
        post.post_id,
        RemoteStatus.PUBLISHED,
        f"https://bsky.app/profile/{DID}/post/{rkey}",
    )
    record = bluesky.record_of(rkey)
    assert record["text"] == "Part 2 #studio"
    assert record["createdAt"] == "2026-12-22T12:00:00.000Z"
    assert record["embed"] == {
        "$type": "app.bsky.embed.video",
        "video": {"$type": "blob", "size": 10},
        "aspectRatio": {"width": 1080, "height": 1920},
    }


def test_the_record_key_is_a_tid(
    adapter: BlueskyAdapter, credentials: Credentials
) -> None:
    rkey = rkey_of(adapter.publish(credentials, request()))

    assert len(rkey) == 13
    assert set(rkey) <= set("234567abcdefghijklmnopqrstuvwxyz")
    assert rkey[0] in "234567abcdefghij", "the top bit is zero"


def test_hashtags_and_links_are_marked_by_their_bytes(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    caption = "Café tour #studio, see https://pushit.app/x. #2026 #été"

    post = adapter.publish(credentials, request(caption=caption))

    facets = bluesky.record_of(rkey_of(post))["facets"]
    data = caption.encode()
    marked = [
        (data[f["index"]["byteStart"] : f["index"]["byteEnd"]].decode(), f["features"])
        for f in facets
    ]
    assert marked == [
        ("#studio", [{"$type": "app.bsky.richtext.facet#tag", "tag": "studio"}]),
        (
            "https://pushit.app/x",
            [{"$type": "app.bsky.richtext.facet#link", "uri": "https://pushit.app/x"}],
        ),
        ("#été", [{"$type": "app.bsky.richtext.facet#tag", "tag": "été"}]),
    ]


def test_a_plain_caption_has_no_facets(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request(caption="Just a short"))

    assert "facets" not in bluesky.record_of(rkey_of(post))


def test_a_long_caption_is_cut_to_300_characters(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request(caption="é" * 400))

    assert bluesky.record_of(rkey_of(post))["text"] == "é" * 300


def test_without_its_size_the_video_has_no_aspect_ratio(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request(width=None, height=None))

    assert "aspectRatio" not in bluesky.record_of(rkey_of(post))["embed"]


def test_a_video_still_being_prepared_is_processing(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.jobs_become = "JOB_STATE_ENCODING"

    post = adapter.publish(credentials, request())

    assert post.status == RemoteStatus.PROCESSING
    assert bluesky.records == {}


def test_status_makes_the_post_once_the_video_is_ready(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.jobs_become = "JOB_STATE_ENCODING"
    waiting = adapter.publish(credentials, request())
    bluesky.jobs["job-1"] = Job("JOB_STATE_COMPLETED", {"$type": "blob", "size": 10})

    post = adapter.status(credentials, waiting.post_id)

    assert post.status == RemoteStatus.PUBLISHED
    assert post.post_id == waiting.post_id
    assert bluesky.record_of(rkey_of(post))["text"] == "Part 2 #studio"


def test_a_video_bluesky_gave_up_fails_the_post(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.jobs_become = "JOB_STATE_ENCODING"
    waiting = adapter.publish(credentials, request())
    bluesky.jobs["job-1"] = Job("JOB_STATE_FAILED", message="Video is too long")

    reason = failure_of(lambda: adapter.status(credentials, waiting.post_id))

    assert reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_an_account_that_may_not_upload_fails_the_post(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    """An e-mail not confirmed yet, or the day's videos used up."""
    bluesky.can_upload = False

    reason = failure_of(lambda: adapter.publish(credentials, request()))

    assert reason == TargetFailureReason.REJECTED_BY_PLATFORM


def test_an_expired_access_token_is_signed_out(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.access.clear()

    reason = failure_of(lambda: adapter.publish(credentials, request()))

    assert reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_a_video_service_outage_is_a_network_error(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.fail("POST", UPLOAD, answer(503))

    reason = failure_of(lambda: adapter.publish(credentials, request()))

    assert reason == TargetFailureReason.NETWORK


def test_an_upload_cut_short_is_a_network_error(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.cut_after = 1

    reason = failure_of(lambda: adapter.publish(credentials, request()))

    assert reason == TargetFailureReason.NETWORK


def test_a_lost_upload_answer_never_makes_a_second_post(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    """Bluesky knows the video by its bytes and names the job it has."""
    bluesky.fail("POST", UPLOAD, LOST, after_it_worked=True)
    with pytest.raises(PlatformError):
        adapter.publish(credentials, request())

    assert adapter.exists(credentials, request()) is None
    post = adapter.publish(credentials, request())

    assert post.status == RemoteStatus.PUBLISHED
    assert len(bluesky.records) == 1
    assert len(bluesky.jobs) == 1


def test_a_lost_post_answer_is_found_by_its_record(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.fail("POST", CREATE, LOST, after_it_worked=True)

    post = adapter.publish(credentials, request())

    assert post.status == RemoteStatus.PUBLISHED
    assert list(bluesky.records) == [rkey_of(post)]


def test_a_post_made_twice_is_one_post(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    """Its record key is chosen before: Bluesky refuses a second one."""
    first = adapter.publish(credentials, request())

    again = adapter.publish(credentials, request())

    assert again == first
    assert len(bluesky.records) == 1


def test_exists_knows_a_post_still_being_prepared(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.jobs_become = "JOB_STATE_ENCODING"
    waiting = adapter.publish(credentials, request())

    assert adapter.exists(credentials, request()) == waiting


def test_exists_knows_nothing_of_another_request(
    adapter: BlueskyAdapter, credentials: Credentials
) -> None:
    assert adapter.exists(credentials, request()) is None


def test_the_caption_edited_before_the_post_is_made_is_the_one_posted(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.jobs_become = "JOB_STATE_ENCODING"
    adapter.publish(credentials, request())
    bluesky.jobs["job-1"] = Job("JOB_STATE_COMPLETED", {"$type": "blob", "size": 10})

    post = adapter.publish(credentials, request(caption="Part 3"))

    assert bluesky.record_of(rkey_of(post))["text"] == "Part 3"
    assert len(bluesky.jobs) == 1, "the video is sent once"


def test_the_link_of_a_post_bluesky_no_longer_has_is_removed(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request())
    bluesky.records.clear()

    assert adapter.status(credentials, post.post_id).status == RemoteStatus.REMOVED


def test_deletes_the_post(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request())

    adapter.delete(credentials, post.post_id)

    assert bluesky.records == {}
    assert adapter.status(credentials, post.post_id).status == RemoteStatus.REMOVED


def test_deleting_a_post_already_gone_succeeds(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request())
    bluesky.records.clear()

    adapter.delete(credentials, post.post_id)


def test_a_post_deleted_while_its_video_is_prepared_never_goes_up(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    bluesky.jobs_become = "JOB_STATE_ENCODING"
    waiting = adapter.publish(credentials, request())
    adapter.delete(credentials, waiting.post_id)
    bluesky.jobs["job-1"] = Job("JOB_STATE_COMPLETED", {"$type": "blob", "size": 10})

    post = adapter.status(credentials, waiting.post_id)

    assert post.status == RemoteStatus.REMOVED
    assert bluesky.records == {}


def test_a_delete_with_an_ended_sign_in_is_signed_out(
    adapter: BlueskyAdapter, bluesky: FakeBluesky, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request())
    bluesky.access.clear()

    reason = failure_of(lambda: adapter.delete(credentials, post.post_id))

    assert reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_stats_are_likes_and_replies(
    adapter: BlueskyAdapter, credentials: Credentials
) -> None:
    """Bluesky counts no views."""
    post = adapter.publish(credentials, request())

    assert adapter.stats(credentials, post.post_id) == RemoteStats(
        views=0, likes=4, comments=2
    )


def test_editing_is_never_asked_for(
    adapter: BlueskyAdapter, credentials: Credentials
) -> None:
    """Bluesky allows edits for five minutes after posting, in beta: too soon
    for pushIt's edits, so the capabilities name no field."""
    assert adapter.capabilities.editable_fields == frozenset()

    reason = failure_of(
        lambda: adapter.edit(credentials, "at://x", title=None, caption="Part 3")
    )

    assert reason == TargetFailureReason.REJECTED_BY_PLATFORM
