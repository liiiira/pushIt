"""The pipeline with the real YouTube adapter, on a fake Google: one post,
whatever is lost on the way."""

import datetime as dt
from typing import Any

import pytest
import requests

from pushit.accounts.choices import AccountHealth
from pushit.accounts.services import health_of
from pushit.core.choices import Platform
from pushit.platforms import registry, youtube
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.youtube import YoutubeAdapter
from pushit.posts.choices import TargetStatus
from pushit.posts.models import PostTarget
from pushit.publishing import pipeline
from pushit.publishing.calls import Retry
from tests.platforms.fake_google import TOKEN, UPLOAD, VIDEO_URL, FakeGoogle, answer
from tests.posts.factories import AccountFactory, PostFactory, TargetFactory

pytestmark = pytest.mark.django_db


@pytest.fixture
def google(settings: Any, monkeypatch: pytest.MonkeyPatch) -> FakeGoogle:
    settings.YOUTUBE_CLIENT_ID = "client"
    settings.YOUTUBE_CLIENT_SECRET = "secret"
    monkeypatch.setattr(
        pipeline.storage, "download_url", lambda key, *, seconds: VIDEO_URL
    )
    fake = FakeGoogle()
    monkeypatch.setitem(registry._REAL, Platform.YOUTUBE, YoutubeAdapter(http=fake))
    return fake


@pytest.fixture
def target(google: FakeGoogle) -> PostTarget:
    """Due, on an account whose sign-in has no known end."""
    post = PostFactory(title="Tour", caption="Part 2")
    account = AccountFactory(
        user=post.user, refresh_token="refresh-1", sign_in_expires_at=None
    )
    target = TargetFactory(post=post, account=account)
    pipeline.take_due_targets()
    return target


def test_a_post_goes_live_on_youtube(target: PostTarget, google: FakeGoogle) -> None:
    assert pipeline.publish(target.pk) is None
    target.refresh_from_db()
    assert (target.status, target.remote_id) == (TargetStatus.PROCESSING, "video-1")
    assert google.videos["video-1"]["snippet"]["title"] == "Tour"


def test_an_upload_whose_answer_was_lost_is_never_sent_twice(
    target: PostTarget, google: FakeGoogle
) -> None:
    google.fail("PUT", UPLOAD, requests.ReadTimeout(), after_it_worked=True)

    assert pipeline.publish(target.pk) == Retry(after=dt.timedelta(minutes=1))
    assert pipeline.publish(target.pk) is None

    target.refresh_from_db()
    assert (target.status, target.remote_id) == (TargetStatus.PROCESSING, "video-1")
    assert list(google.videos) == ["video-1"]


def test_an_upload_cut_short_goes_on_where_it_stopped(
    target: PostTarget, google: FakeGoogle, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(youtube, "_CHUNK", 4)
    google.fail("PUT", UPLOAD, requests.ConnectionError(), skip=1)

    assert pipeline.publish(target.pk) == Retry(after=dt.timedelta(minutes=1))
    assert pipeline.publish(target.pk) is None

    target.refresh_from_db()
    assert target.status == TargetStatus.PROCESSING
    assert list(google.videos) == google.finished == ["video-1"]


def test_the_log_says_why_an_attempt_failed(
    target: PostTarget, google: FakeGoogle, caplog: pytest.LogCaptureFixture
) -> None:
    google.fail("PUT", UPLOAD, requests.ReadTimeout("upload_id=secret"))

    pipeline.publish(target.pk)

    [record] = caplog.records
    assert record.getMessage() == (
        f"Attempt 1 to publish target {target.pk} (youtube) failed: "
        "network, ReadTimeout"
    )


def test_a_sign_in_google_ended_fails_the_target_and_expires_the_account(
    target: PostTarget, google: FakeGoogle
) -> None:
    """Google gave no end for it, so nothing else would ever show it."""
    ended = answer(400, {"error": "invalid_grant"})
    google.fail("POST", TOKEN, ended)
    google.fail("POST", TOKEN, ended)

    assert pipeline.publish(target.pk) is None

    target.refresh_from_db()
    assert (target.status, target.failure_reason) == (
        TargetStatus.FAILED,
        TargetFailureReason.SIGN_IN_EXPIRED,
    )
    assert health_of(target.account) == AccountHealth.EXPIRED
