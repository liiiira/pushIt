"""Posting a video on TikTok with a direct post: the creator's options first,
then the video in parts, then TikTok's processing. And what TikTok's API
can't do: delete, edit, count."""

import datetime as dt
from typing import Any

import pytest
import requests

from pushit.platforms import tiktok as tiktok_module
from pushit.platforms.adapter import (
    Credentials,
    NotPermittedError,
    PlatformError,
    PublishRequest,
    RemotePost,
    TikTokOptions,
)
from pushit.platforms.choices import RemoteStatus, TargetFailureReason, TikTokPrivacy
from pushit.platforms.tiktok import TikTokAdapter
from tests.platforms.fake_http import VIDEO_URL, answer
from tests.platforms.fake_tiktok import (
    CLIENT_KEY,
    CLIENT_SECRET,
    FORWARDER,
    INIT,
    STATUS,
    UPLOADS,
    USERNAME,
    FakeTikTok,
)

NOW = dt.datetime(2026, 12, 22, 12, tzinfo=dt.UTC)
LOST = requests.ReadTimeout("no answer")
ONLY_ME = TikTokOptions(privacy=TikTokPrivacy.ONLY_ME)

pytestmark = pytest.mark.usefixtures("frozen")


@pytest.fixture(autouse=True)
def _keys(settings: Any) -> None:
    settings.TIKTOK_CLIENT_KEY = CLIENT_KEY
    settings.TIKTOK_CLIENT_SECRET = CLIENT_SECRET
    settings.TIKTOK_REDIRECT_URI = FORWARDER
    # As if TikTok had audited pushIt: every privacy the account offers.
    settings.TIKTOK_AUDITED = True


@pytest.fixture
def tiktok() -> FakeTikTok:
    return FakeTikTok()


@pytest.fixture
def adapter(tiktok: FakeTikTok) -> TikTokAdapter:
    return TikTokAdapter(http=tiktok)


@pytest.fixture
def credentials(tiktok: FakeTikTok) -> Credentials:
    made = tiktok.tokens()
    return Credentials(made["access_token"], made["refresh_token"], None)


def request(**changes: Any) -> PublishRequest:
    fields = {
        "reference": "target-1",
        "video_url": VIDEO_URL,
        "caption": "Studio tour #studio",
        "cover_at": dt.timedelta(seconds=1.5),
        "tiktok": ONLY_ME,
        "duration": dt.timedelta(seconds=42),
    }
    return PublishRequest(**fields | changes)


def failure_of(call: Any) -> PlatformError:
    with pytest.raises(PlatformError) as raised:
        call()
    assert "act." not in str(raised.value)
    assert "upload_token" not in str(raised.value)
    assert "s3cret" not in str(raised.value)
    return raised.value


def test_posts_the_video_privately(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request())

    assert post.status == RemoteStatus.PUBLISHED
    assert post.url is None, "TikTok names no post that only its creator sees"
    (made,) = tiktok.complete()
    assert post.post_id in tiktok.publishes
    assert (made.title, made.privacy, made.cover_ms) == (
        "Studio tour #studio",
        "SELF_ONLY",
        1500,
    )


def test_comments_duet_and_stitch_stay_off_unless_allowed(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    adapter.publish(credentials, request())

    (made,) = tiktok.complete()
    assert made.disabled == {
        "disable_comment": True,
        "disable_duet": True,
        "disable_stitch": True,
    }


def test_what_the_creator_allows_is_sent_unless_turned_off_on_tiktok(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    """The fake's creator turned Stitch off in TikTok."""
    options = TikTokOptions(
        privacy=TikTokPrivacy.ONLY_ME,
        allow_comments=True,
        allow_duet=True,
        allow_stitch=True,
    )

    adapter.publish(credentials, request(tiktok=options))

    (made,) = tiktok.complete()
    assert made.disabled == {
        "disable_comment": False,
        "disable_duet": False,
        "disable_stitch": True,
    }


@pytest.mark.parametrize(
    ("your_brand", "branded_content"),
    [(False, False), (True, False), (False, True), (True, True)],
)
def test_commercial_content_is_disclosed(
    adapter: TikTokAdapter,
    tiktok: FakeTikTok,
    credentials: Credentials,
    your_brand: bool,
    branded_content: bool,
) -> None:
    options = TikTokOptions(
        privacy=TikTokPrivacy.FOLLOWERS,
        your_brand=your_brand,
        branded_content=branded_content,
    )

    adapter.publish(credentials, request(tiktok=options))

    (made,) = tiktok.complete()
    assert made.commercial == {
        "brand_organic_toggle": your_brand,
        "brand_content_toggle": branded_content,
    }


def test_a_post_others_see_has_its_link(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    options = TikTokOptions(privacy=TikTokPrivacy.FOLLOWERS)

    post = adapter.publish(credentials, request(tiktok=options))

    (made,) = tiktok.complete()
    assert post.url == f"https://www.tiktok.com/@{USERNAME}/video/{made.post_id}"


def test_a_long_caption_is_cut_to_2200_characters(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    adapter.publish(credentials, request(caption="é" * 2500))

    (made,) = tiktok.complete()
    assert made.title == "é" * 2200


def test_an_emoji_counts_twice_as_tiktok_counts(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    adapter.publish(credentials, request(caption="🎬" * 1500))

    (made,) = tiktok.complete()
    assert made.title == "🎬" * 1100


def test_a_privacy_the_account_does_not_offer_is_refused_before_sending(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.privacy_options = ["FOLLOWER_OF_CREATOR", "SELF_ONLY"]
    options = TikTokOptions(privacy=TikTokPrivacy.EVERYONE)

    error = failure_of(lambda: adapter.publish(credentials, request(tiktok=options)))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert tiktok.calls_to("POST", INIT) == []


def test_a_post_without_a_privacy_is_refused(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    error = failure_of(lambda: adapter.publish(credentials, request(tiktok=None)))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert tiktok.publishes == {}


def test_a_video_longer_than_the_account_may_post_is_refused(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.max_duration_s = 60
    long = request(duration=dt.timedelta(seconds=61))

    error = failure_of(lambda: adapter.publish(credentials, long))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert "1 min" in str(error)
    assert tiktok.publishes == {}


def test_without_a_longest_video_from_tiktok_a_long_one_is_sent(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.max_duration_s = None

    adapter.publish(credentials, request(duration=dt.timedelta(minutes=9)))

    assert len(tiktok.publishes) == 1


def test_a_creator_who_may_not_post_now_is_refused(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.cannot_post = "spam_risk_too_many_posts"

    error = failure_of(lambda: adapter.publish(credentials, request()))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert tiktok.publishes == {}


def test_until_tiktok_audits_pushit_a_post_is_seen_by_its_creator_only(
    adapter: TikTokAdapter,
    tiktok: FakeTikTok,
    credentials: Credentials,
    settings: Any,
) -> None:
    settings.TIKTOK_AUDITED = False
    options = TikTokOptions(privacy=TikTokPrivacy.FOLLOWERS)

    error = failure_of(lambda: adapter.publish(credentials, request(tiktok=options)))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert tiktok.publishes == {}


def test_until_tiktok_audits_pushit_the_account_must_be_private(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.account_is_private = False

    error = failure_of(lambda: adapter.publish(credentials, request()))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert "private" in str(error)


def test_an_expired_access_token_is_signed_out(
    adapter: TikTokAdapter, tiktok: FakeTikTok
) -> None:
    ended = Credentials("act.ended", "rft.ended", None)

    error = failure_of(lambda: adapter.publish(ended, request()))

    assert error.reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_a_storage_outage_is_a_network_error(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.fail("GET", VIDEO_URL, answer(503, b""))

    error = failure_of(lambda: adapter.publish(credentials, request()))

    assert error.reason == TargetFailureReason.NETWORK
    assert tiktok.publishes == {}


def test_a_large_video_goes_in_parts_the_last_taking_the_rest(
    adapter: TikTokAdapter,
    tiktok: FakeTikTok,
    credentials: Credentials,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(tiktok_module, "_PART", 4)
    tiktok.video = b"0123456789"

    adapter.publish(credentials, request())

    (made,) = tiktok.complete()
    assert (made.part, made.parts) == (4, 2)
    ranges = [
        call["headers"]["Content-Range"] for call in tiktok.calls_to("PUT", UPLOADS)
    ]
    assert ranges == ["bytes 0-3/10", "bytes 4-9/10"]


def test_a_video_smaller_than_a_part_goes_whole(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    adapter.publish(credentials, request())

    (made,) = tiktok.complete()
    assert (made.part, made.parts) == (len(tiktok.video), 1)


def test_the_part_size_is_within_tiktok_s_bounds() -> None:
    """At least 5 MB and at most 64 MB; the last part, at most 128 MB."""
    assert 5 * 1024 * 1024 <= tiktok_module._PART <= 64 * 1000 * 1000
    assert 2 * tiktok_module._PART <= 128 * 1000 * 1000


def test_an_upload_cut_short_is_sent_again_from_the_start(
    adapter: TikTokAdapter,
    tiktok: FakeTikTok,
    credentials: Credentials,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(tiktok_module, "_PART", 4)
    tiktok.cut_after = 2

    error = failure_of(lambda: adapter.publish(credentials, request()))
    assert error.reason == TargetFailureReason.NETWORK
    assert adapter.exists(credentials, request()) is None

    post = adapter.publish(credentials, request())

    assert post.status == RemoteStatus.PUBLISHED
    assert len(tiktok.complete()) == 1


def test_a_lost_answer_to_the_last_part_never_makes_a_second_post(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.fail("PUT", UPLOADS, LOST, after_it_worked=True)
    failure_of(lambda: adapter.publish(credentials, request()))

    found = adapter.exists(credentials, request())

    (publish_id,) = tiktok.publishes
    assert found == RemotePost(publish_id, RemoteStatus.PUBLISHED)


def test_a_video_still_being_processed_is_processing(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.becomes = "PROCESSING_UPLOAD"

    post = adapter.publish(credentials, request())

    assert post.status == RemoteStatus.PROCESSING
    assert adapter.exists(credentials, request()) == post
    tiktok.publishes[post.post_id].status = "PUBLISH_COMPLETE"
    assert adapter.status(credentials, post.post_id).status == RemoteStatus.PUBLISHED


def test_a_video_tiktok_refused_fails_the_post(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.becomes = "FAILED"

    error = failure_of(lambda: adapter.publish(credentials, request()))

    assert error.reason == TargetFailureReason.REJECTED_BY_PLATFORM
    assert "duration_check_failed" in str(error)


def test_a_post_whose_approval_was_removed_is_signed_out(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.becomes = "FAILED"
    tiktok.fail_reason = "auth_removed"

    error = failure_of(lambda: adapter.publish(credentials, request()))

    assert error.reason == TargetFailureReason.SIGN_IN_EXPIRED


def test_a_publish_id_tiktok_no_longer_knows_is_unknown_not_removed(
    adapter: TikTokAdapter, credentials: Credentials
) -> None:
    """TikTok may forget a publish id; the post may well still be there."""
    error = failure_of(lambda: adapter.status(credentials, "v_pub_file~v2-1.404"))

    assert error.reason == TargetFailureReason.UNKNOWN


def test_exists_knows_nothing_of_another_request(
    adapter: TikTokAdapter, credentials: Credentials
) -> None:
    adapter.publish(credentials, request())

    assert adapter.exists(credentials, request(reference="target-2")) is None


def test_the_upload_link_never_reaches_a_log(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    tiktok.fail("PUT", UPLOADS, answer(500, b"upload_token=Xza123"))

    failure_of(lambda: adapter.publish(credentials, request()))


def test_the_api_has_no_delete(
    adapter: TikTokAdapter, credentials: Credentials
) -> None:
    with pytest.raises(NotPermittedError):
        adapter.delete(credentials, "v_pub_file~v2-1.1")


def test_the_api_has_no_edit(adapter: TikTokAdapter, credentials: Credentials) -> None:
    with pytest.raises(NotPermittedError):
        adapter.edit(credentials, "v_pub_file~v2-1.1", title=None, caption="new")


def test_the_api_has_no_numbers(
    adapter: TikTokAdapter, credentials: Credentials
) -> None:
    with pytest.raises(NotPermittedError):
        adapter.stats(credentials, "v_pub_file~v2-1.1")


def test_the_status_is_asked_with_the_publish_id(
    adapter: TikTokAdapter, tiktok: FakeTikTok, credentials: Credentials
) -> None:
    post = adapter.publish(credentials, request())

    assert tiktok.calls_to("POST", STATUS)[-1]["json"] == {"publish_id": post.post_id}
