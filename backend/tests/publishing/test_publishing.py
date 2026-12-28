import datetime as dt
from typing import Any

import pytest
from django.conf import settings as django_settings
from django.utils import timezone

from pushit.accounts.choices import AccountHealth
from pushit.accounts.services import health_of
from pushit.accounts.tasks import keep_sign_ins_fresh
from pushit.activity.choices import ActivityKind
from pushit.activity.models import ActivityItem
from pushit.activity.services import register_device
from pushit.core.choices import AccountMode, Platform
from pushit.platforms.adapter import (
    Credentials,
    PublishRequest,
    RemotePost,
    TikTokOptions,
)
from pushit.platforms.choices import RemoteStatus, TargetFailureReason, TikTokPrivacy
from pushit.platforms.sandbox import FAILURES_VARIABLE, SandboxAdapter
from pushit.posts.choices import TargetStatus
from pushit.posts.content import TikTokSettings
from pushit.posts.models import PostTarget
from pushit.publishing import pipeline, tasks
from pushit.publishing.calls import MAX_ATTEMPTS
from pushit.publishing.tasks import publish_target, tick
from tests.activity.recording_sender import RecordingSender
from tests.platforms.dead_tokens import kill
from tests.posts.factories import AccountFactory, PostFactory, TargetFactory

pytestmark = pytest.mark.django_db


@pytest.fixture
def run(django_capture_on_commit_callbacks):
    """One beat tick, with what it queues run as the workers would."""

    def tick_once() -> None:
        with django_capture_on_commit_callbacks(execute=True):
            tick()

    return tick_once


@pytest.fixture(autouse=True)
def pushes(settings: Any) -> list:
    settings.PUSH_SENDER = "tests.activity.recording_sender.RecordingSender"
    RecordingSender.sent.clear()
    return RecordingSender.sent


def fresh(target: PostTarget) -> PostTarget:
    return PostTarget.objects.get(pk=target.pk)


def remote_posts_for(target: PostTarget) -> list[str]:
    """Every post the sandbox made for this target."""
    return SandboxAdapter(Platform(target.platform))._ids(str(target.pk))


def activity_of(target: PostTarget) -> list[tuple]:
    return list(
        ActivityItem.objects.filter(user=target.post.user)
        .order_by("occurred_at", "kind")
        .values_list("kind", "platform", "platform_count")
    )


class TestPublishing:
    def test_a_due_target_is_published(self, run) -> None:
        target = TargetFactory()

        run()
        assert fresh(target).status == TargetStatus.PROCESSING
        assert fresh(target).remote_id == remote_posts_for(target)[0]

        run()
        published = fresh(target)
        assert published.status == TargetStatus.PUBLISHED
        assert published.url
        assert published.published_at is not None

    def test_a_target_not_yet_due_waits(self, run) -> None:
        target = TargetFactory(scheduled_at=timezone.now() + dt.timedelta(minutes=1))

        run()

        assert fresh(target).status == TargetStatus.SCHEDULED

    def test_a_draft_is_never_published(self, run) -> None:
        target = TargetFactory(post=PostFactory(is_draft=True))

        run()

        assert fresh(target).status == TargetStatus.SCHEDULED

    def test_each_change_marks_the_post_changed(self, run) -> None:
        target = TargetFactory()
        before = target.post.updated_at

        run()

        target.post.refresh_from_db()
        assert target.post.updated_at > before

    def test_the_platform_gets_its_caption_title_and_video(
        self, run, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        asked: list[PublishRequest] = []

        class Spy(SandboxAdapter):
            def publish(self, credentials, request):
                asked.append(request)
                return super().publish(credentials, request)

        monkeypatch.setattr(pipeline, "adapter_for", Spy)
        post = PostFactory(
            title="Tour",
            caption="Shared caption",
            copies=[{"platform": "youtube", "title": None, "text": "For YouTube"}],
        )
        target = TargetFactory(post=post)

        run()

        [request] = asked
        assert request.reference == str(target.pk)
        assert (request.title, request.caption) == ("Tour", "For YouTube")
        assert post.video.storage_key in request.video_url
        assert (request.width, request.height) == (1080, 1920)

    def test_a_platform_without_titles_gets_none(
        self, run, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        asked: list[PublishRequest] = []

        class Spy(SandboxAdapter):
            def publish(self, credentials, request):
                asked.append(request)
                return super().publish(credentials, request)

        monkeypatch.setattr(pipeline, "adapter_for", Spy)
        post = PostFactory(title="Tour", caption="Shared caption")
        TargetFactory(post=post, platform=Platform.FACEBOOK)

        run()

        [request] = asked
        assert (request.title, request.caption) == (None, "Shared caption")

    @pytest.mark.parametrize(
        ("commercial", "kinds"),
        [(True, (True, True)), (False, (False, False))],
        ids=["disclosed", "kinds left from before the toggle went off"],
    )
    def test_tiktok_gets_its_choices(
        self, run, monkeypatch: pytest.MonkeyPatch, commercial, kinds
    ) -> None:
        asked: list[PublishRequest] = []

        class Spy(SandboxAdapter):
            def publish(self, credentials, request):
                asked.append(request)
                return super().publish(credentials, request)

        monkeypatch.setattr(pipeline, "adapter_for", Spy)
        settings = TikTokSettings(
            TikTokPrivacy.ONLY_ME,
            allow_comments=True,
            is_commercial=commercial,
            your_brand=True,
            branded_content=True,
        )
        post = PostFactory(tiktok=settings)
        TargetFactory(post=post, platform=Platform.TIKTOK)

        run()

        [request] = asked
        assert request.tiktok == TikTokOptions(
            TikTokPrivacy.ONLY_ME,
            allow_comments=True,
            allow_duet=False,
            allow_stitch=False,
            your_brand=kinds[0],
            branded_content=kinds[1],
        )
        assert request.duration == dt.timedelta(milliseconds=post.video.duration_ms)


class TestAssisted:
    def test_waits_for_the_creator_with_a_reminder(self, run, pushes) -> None:
        post = PostFactory()
        account = AccountFactory(
            user=post.user, platform=Platform.INSTAGRAM, mode=AccountMode.ASSISTED
        )
        target = TargetFactory(post=post, platform=Platform.INSTAGRAM, account=account)
        register_device(post.user, "phone")

        run()

        assert fresh(target).status == TargetStatus.AWAITING_USER
        assert activity_of(target) == [
            (ActivityKind.ASSISTED_REMINDER, "instagram", None)
        ]
        assert pushes == [
            (
                "phone",
                {
                    "kind": "assistedReminder",
                    "post_id": str(post.pk),
                    "post_title": "Studio tour, part 2",
                    "platform": "instagram",
                },
            )
        ]


class TestFailures:
    def test_without_an_account_the_target_fails(self, run) -> None:
        target = TargetFactory(account=None)

        run()

        failed = fresh(target)
        assert failed.status == TargetStatus.FAILED
        assert failed.failure_reason == TargetFailureReason.SIGN_IN_EXPIRED
        assert activity_of(target) == [(ActivityKind.FAILED, "youtube", None)]

    def test_an_expired_sign_in_fails_the_target(self, run) -> None:
        post = PostFactory()
        account = AccountFactory(
            user=post.user,
            refresh_token=None,
            sign_in_expires_at=timezone.now() - dt.timedelta(days=1),
        )
        target = TargetFactory(post=post, account=account)

        run()

        assert fresh(target).failure_reason == TargetFailureReason.SIGN_IN_EXPIRED

    def test_a_refusal_fails_at_once(self, run, monkeypatch) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:publish:rejectedByPlatform")
        target = TargetFactory()

        run()

        failed = fresh(target)
        assert (failed.status, failed.failure_reason, failed.attempts) == (
            TargetStatus.FAILED,
            TargetFailureReason.REJECTED_BY_PLATFORM,
            1,
        )

    def test_network_errors_are_tried_again_then_fail(self, run, monkeypatch) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:publish:network")
        target = TargetFactory()

        run()

        failed = fresh(target)
        assert (failed.status, failed.failure_reason, failed.attempts) == (
            TargetStatus.FAILED,
            TargetFailureReason.NETWORK,
            MAX_ATTEMPTS,
        )
        assert activity_of(target) == [(ActivityKind.FAILED, "youtube", None)]


class TestSignedOut:
    """The platform refuses the account's tokens before their known end."""

    @staticmethod
    def due(**account_fields: Any) -> PostTarget:
        account = AccountFactory(**{"refresh_token": "refresh"} | account_fields)
        return TargetFactory(post__user=account.user, account=account)

    @staticmethod
    def health(target: PostTarget) -> AccountHealth:
        return health_of(fresh(target).account)

    def test_a_stale_access_token_is_renewed_and_the_post_made(self, run) -> None:
        target = self.due()
        kill("access")

        run()

        assert fresh(target).status == TargetStatus.PROCESSING
        assert len(remote_posts_for(target)) == 1
        assert self.health(target) == AccountHealth.CONNECTED

    @pytest.mark.parametrize("refresh_token", ["refresh", None])
    def test_an_ended_sign_in_expires_the_account_and_reminds_once(
        self, run, refresh_token: str | None
    ) -> None:
        target = self.due(refresh_token=refresh_token)
        kill("access", "refresh")

        run()
        keep_sign_ins_fresh()
        keep_sign_ins_fresh()

        assert fresh(target).failure_reason == TargetFailureReason.SIGN_IN_EXPIRED
        assert self.health(target) == AccountHealth.EXPIRED
        assert activity_of(target) == [
            (ActivityKind.FAILED, "youtube", None),
            (ActivityKind.RECONNECT_NEEDED, "youtube", None),
        ]

    def test_a_processing_post_is_asked_about_again_once_renewed(self, run) -> None:
        target = self.due()
        run()
        kill(fresh(target).account.access_token)

        run()

        assert fresh(target).status == TargetStatus.PUBLISHED

    def test_a_processing_post_fails_when_the_sign_in_ended(self, run) -> None:
        target = self.due()
        run()
        kill("access", "refresh")

        run()

        assert fresh(target).failure_reason == TargetFailureReason.SIGN_IN_EXPIRED
        assert self.health(target) == AccountHealth.EXPIRED

    def test_a_platform_that_still_refuses_after_a_renewal_is_not_asked_forever(
        self, run, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        target = self.due()
        run()
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:status:signInExpired")

        run()

        assert fresh(target).failure_reason == TargetFailureReason.SIGN_IN_EXPIRED
        assert self.health(target) == AccountHealth.CONNECTED


class TestNeverTwice:
    def test_a_lost_answer_is_found_instead_of_published_again(
        self, run, monkeypatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:publish_answer:network")
        target = TargetFactory()

        run()

        assert len(remote_posts_for(target)) == 1
        found = fresh(target)
        assert found.status == TargetStatus.PROCESSING
        assert found.remote_id == remote_posts_for(target)[0]

    def test_a_target_stuck_uploading_is_taken_up_again(self, run) -> None:
        target = TargetFactory(
            status=TargetStatus.UPLOADING,
            attempts=1,
            attempt_started_at=timezone.now() - dt.timedelta(minutes=31),
        )
        # The platform made the post, then the worker died before saving it.
        SandboxAdapter(Platform.YOUTUBE).publish(
            Credentials("access", None, None),
            PublishRequest(reference=str(target.pk), video_url="", caption=""),
        )

        run()

        assert fresh(target).status == TargetStatus.PROCESSING
        assert len(remote_posts_for(target)) == 1

    def test_out_of_attempts_the_platform_is_only_asked(self, run) -> None:
        target = TargetFactory(
            status=TargetStatus.UPLOADING,
            attempts=MAX_ATTEMPTS,
            attempt_started_at=timezone.now() - dt.timedelta(minutes=31),
        )

        run()

        failed = fresh(target)
        assert (failed.status, failed.failure_reason) == (
            TargetStatus.FAILED,
            TargetFailureReason.UNKNOWN,
        )
        assert remote_posts_for(target) == []

    def test_out_of_attempts_a_post_the_platform_has_is_kept(self, run) -> None:
        target = TargetFactory(
            status=TargetStatus.UPLOADING,
            attempts=MAX_ATTEMPTS,
            attempt_started_at=timezone.now() - dt.timedelta(minutes=31),
        )
        SandboxAdapter(Platform.YOUTUBE).publish(
            Credentials("access", None, None),
            PublishRequest(reference=str(target.pk), video_url="", caption=""),
        )

        run()

        assert fresh(target).status == TargetStatus.PROCESSING
        assert len(remote_posts_for(target)) == 1

    def test_a_recent_upload_is_left_to_its_worker(self, run) -> None:
        target = TargetFactory(
            status=TargetStatus.UPLOADING,
            attempts=1,
            attempt_started_at=timezone.now() - dt.timedelta(minutes=2),
        )

        run()

        assert fresh(target).status == TargetStatus.UPLOADING
        assert remote_posts_for(target) == []

    def test_a_target_taken_meanwhile_is_not_published(self, run) -> None:
        target = TargetFactory(status=TargetStatus.PUBLISHED)

        publish_target(str(target.pk))

        assert remote_posts_for(target) == []


class TestProcessing:
    def test_a_post_still_processing_is_not_marked_changed(
        self, run, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        class StillProcessing(SandboxAdapter):
            def status(self, credentials, post_id):
                return RemotePost(post_id, RemoteStatus.PROCESSING)

        monkeypatch.setattr(pipeline, "adapter_for", StillProcessing)
        target = TargetFactory(status=TargetStatus.PROCESSING, remote_id="remote-1")
        before = PostTarget.objects.get(pk=target.pk).post.updated_at

        run()

        assert fresh(target).status == TargetStatus.PROCESSING
        assert fresh(target).post.updated_at == before

    def test_without_a_sign_in_it_fails_as_expired(self, run) -> None:
        target = TargetFactory(
            status=TargetStatus.PROCESSING, remote_id="remote-1", account=None
        )

        run()

        assert fresh(target).status == TargetStatus.FAILED
        assert fresh(target).failure_reason == TargetFailureReason.SIGN_IN_EXPIRED

    def test_a_refusal_fails_it_with_the_platform_s_reason(
        self, run, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:status:rejectedByPlatform")
        target = TargetFactory(status=TargetStatus.PROCESSING, remote_id="remote-1")

        run()

        assert fresh(target).status == TargetStatus.FAILED
        assert fresh(target).failure_reason == TargetFailureReason.REJECTED_BY_PLATFORM

    def test_a_network_error_asks_again_next_minute(
        self, run, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:status:network")
        target = TargetFactory(status=TargetStatus.PROCESSING, remote_id="remote-1")

        run()

        assert fresh(target).status == TargetStatus.PROCESSING
        assert fresh(target).failure_reason == ""


class TestFirstStatistics:
    """The first numbers come a minute after the post goes live, not at the
    next hourly run (W1 of the demo check)."""

    @pytest.fixture
    def queued(self, monkeypatch: pytest.MonkeyPatch) -> list:
        asked: list = []
        monkeypatch.setattr(
            tasks.refresh_stats,
            "apply_async",
            lambda args, countdown: asked.append((args, countdown)),
        )
        return asked

    def test_are_asked_for_a_minute_after_it_goes_live(self, run, queued) -> None:
        target = TargetFactory()

        run()
        assert queued == []

        run()
        assert queued == [((str(target.pk),), 60)]

    def test_are_asked_for_once(self, run, queued) -> None:
        TargetFactory()

        run()
        run()
        run()

        assert len(queued) == 1

    def test_a_failed_target_has_none_to_ask_for(
        self, run, queued, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:publish:rejectedByPlatform")
        TargetFactory()

        run()
        run()

        assert queued == []

    def test_are_there_once_the_worker_ran(self, run) -> None:
        target = TargetFactory()

        run()
        run()

        published = fresh(target)
        expected = SandboxAdapter(Platform.YOUTUBE).stats(
            Credentials("access", None, None), published.remote_id
        )
        assert published.stats_refreshed_at is not None
        assert (published.views, published.likes) == (expected.views, expected.likes)


class TestActivity:
    def test_published_once_when_the_last_automatic_target_is_done(
        self, run, pushes
    ) -> None:
        post = PostFactory()
        youtube = TargetFactory(post=post)
        TargetFactory(post=post, platform=Platform.TIKTOK)
        register_device(post.user, "phone")

        run()
        run()
        run()

        assert activity_of(youtube) == [(ActivityKind.PUBLISHED, "", 2)]
        assert [data["kind"] for _, data in pushes] == ["published"]
        assert pushes[0][1]["platform_count"] == "2"

    def test_a_failure_is_reported_and_the_rest_still_published(
        self, run, monkeypatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "tiktok:publish:rejectedByPlatform")
        post = PostFactory()
        youtube = TargetFactory(post=post)
        TargetFactory(post=post, platform=Platform.TIKTOK)

        run()
        run()

        assert sorted(activity_of(youtube)) == [
            (ActivityKind.FAILED, "tiktok", None),
            (ActivityKind.PUBLISHED, "", 1),
        ]

    def test_the_title_is_the_posts_title_or_the_first_line(self, run) -> None:
        titled = PostFactory(title=" Tour ")
        TargetFactory(post=titled, account=None)
        plain = TargetFactory(account=None)

        run()

        titles = dict(
            ActivityItem.objects.values_list("post_id", "post_title").distinct()
        )
        assert titles == {titled.pk: "Tour", plain.post.pk: "Studio tour, part 2"}


def test_tick_runs_every_minute() -> None:
    entry = django_settings.CELERY_BEAT_SCHEDULE["publishing-tick"]

    assert entry["task"] == "pushit.publishing.tasks.tick"
    assert entry["schedule"] == dt.timedelta(minutes=1)
