"""Delete everywhere (docs/API.md §4.6, Deletion; spec F8)."""

import datetime as dt
from typing import Any

import pytest
import time_machine

from pushit.accounts.choices import AccountHealth
from pushit.accounts.services import connect, health_of
from pushit.core.choices import AccountMode, Platform
from pushit.core.storage import ensure_bucket
from pushit.media.models import VideoAsset
from pushit.platforms.adapter import Credentials, NotPermittedError, PublishRequest
from pushit.platforms.sandbox import FAILURES_VARIABLE, SandboxAdapter
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.publishing import deletion
from pushit.publishing.calls import MAX_ATTEMPTS
from pushit.publishing.models import DeletionStep
from pushit.publishing.tasks import forget_finished_deletions
from tests.clients import signed_in
from tests.contract import assert_shape
from tests.platforms.dead_tokens import kill
from tests.posts.factories import AccountFactory, PostFactory, TargetFactory
from tests.users.factories import UserFactory

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("frozen")]

NOW = dt.datetime(2026, 12, 6, 12, 0, tzinfo=dt.UTC)


@pytest.fixture(autouse=True)
def _bucket() -> None:
    """Deleting a post deletes its video's file once committed."""
    ensure_bucket()


@pytest.fixture
def workers(django_capture_on_commit_callbacks):
    """Runs what a request queues, as the workers would, after it commits."""

    def run(request):
        with django_capture_on_commit_callbacks(execute=True):
            return request()

    return run


def start(post: Post, workers=None, *, as_user=None):
    def request():
        return signed_in(as_user or post.user).post(f"/api/v1/posts/{post.pk}/deletion")

    return workers(request) if workers else request()


def look(post: Post, *, as_user=None):
    return signed_in(as_user or post.user).get(f"/api/v1/posts/{post.pk}/deletion")


def outcomes(response) -> dict[str, tuple[str, str]]:
    return {s["platform"]: (s["method"], s["outcome"]) for s in response.json()}


def on_platform(post: Post, platform: Platform, **fields: Any) -> PostTarget:
    """A published target the sandbox has the post for."""
    target = TargetFactory(
        post=post,
        platform=platform,
        account=AccountFactory(user=post.user, platform=platform),
        status=fields.pop("status", TargetStatus.PUBLISHED),
        **fields,
    )
    remote = SandboxAdapter(platform).publish(
        Credentials("access", None, None),
        PublishRequest(reference=str(target.pk), video_url="", caption=""),
    )
    PostTarget.objects.filter(pk=target.pk).update(remote_id=remote.post_id)
    return PostTarget.objects.get(pk=target.pk)


def confirmed(post: Post, platform: Platform) -> PostTarget:
    """Published by the creator on an assisted platform: no remote id."""
    return TargetFactory(post=post, platform=platform, status=TargetStatus.PUBLISHED)


def still_there(target: PostTarget) -> int:
    return SandboxAdapter(Platform(target.platform)).count(str(target.pk))


def confirm(target: PostTarget, workers):
    url = f"/api/v1/posts/{target.post_id}/targets/{target.platform}/confirm"
    return workers(lambda: signed_in(target.post.user).post(url))


class TestStart:
    def test_one_step_per_platform_the_post_is_still_on(self) -> None:
        post = PostFactory()
        on_platform(post, Platform.YOUTUBE)
        confirmed(post, Platform.TIKTOK)
        TargetFactory(
            post=post,
            platform=Platform.FACEBOOK,
            scheduled_at=NOW + dt.timedelta(days=1),
        )
        TargetFactory(post=post, platform=Platform.THREADS, status=TargetStatus.REMOVED)

        response = start(post)

        assert response.status_code == 202
        assert_shape(response.json(), "posts_deletion.json")
        assert outcomes(response) == {
            "youtube": ("automatic", "pending"),
            "tiktok": ("assisted", "awaitingUser"),
            "facebook": ("automatic", "removed"),
        }

    def test_automatic_steps_are_deleted_by_the_workers(self, workers) -> None:
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)
        confirmed(post, Platform.TIKTOK)

        start(post, workers)

        assert outcomes(look(post))["youtube"] == ("automatic", "removed")
        assert still_there(youtube) == 0
        assert PostTarget.objects.get(pk=youtube.pk).status == TargetStatus.REMOVED

    @pytest.mark.parametrize(
        "status",
        [TargetStatus.SCHEDULED, TargetStatus.FAILED, TargetStatus.AWAITING_USER],
    )
    def test_nothing_posted_is_removed_at_once(self, status) -> None:
        post = PostFactory()
        on_platform(post, Platform.YOUTUBE)
        target = TargetFactory(post=post, platform=Platform.INSTAGRAM, status=status)

        response = start(post)

        assert outcomes(response)["instagram"] == ("automatic", "removed")
        assert PostTarget.objects.get(pk=target.pk).status == TargetStatus.REMOVED

    def test_a_draft_is_refused(self) -> None:
        post = PostFactory(is_draft=True)

        assert start(post).status_code == 400

    def test_a_post_of_someone_else_is_not_found(self) -> None:
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)

        response = start(post, as_user=UserFactory())

        assert response.status_code == 404
        assert still_there(youtube) == 1


class TestFinishing:
    def test_when_every_step_is_removed_the_post_and_video_go(self, workers) -> None:
        post = PostFactory()
        on_platform(post, Platform.YOUTUBE)
        tiktok = confirmed(post, Platform.TIKTOK)
        start(post, workers)
        assert Post.objects.filter(pk=post.pk).exists()

        assert confirm(tiktok, workers).status_code == 204

        assert not Post.objects.filter(pk=post.pk).exists()
        assert not VideoAsset.objects.filter(pk=post.video_id).exists()
        assert set(outcomes(look(post)).values()) == {
            ("automatic", "removed"),
            ("assisted", "removed"),
        }

    def test_a_video_another_post_uses_is_kept(self, workers) -> None:
        post = PostFactory()
        PostFactory(user=post.user, video=post.video)
        on_platform(post, Platform.YOUTUBE)

        start(post, workers)

        assert not Post.objects.filter(pk=post.pk).exists()
        assert VideoAsset.objects.filter(pk=post.video_id).exists()

    def test_the_result_is_kept_for_a_day(self, workers) -> None:
        post = PostFactory()
        on_platform(post, Platform.YOUTUBE)
        start(post, workers)

        with time_machine.travel(NOW + dt.timedelta(hours=23), tick=False):
            assert look(post).status_code == 200
        with time_machine.travel(NOW + dt.timedelta(hours=25), tick=False):
            assert look(post).status_code == 404
            forget_finished_deletions()
        assert not DeletionStep.objects.exists()

    def test_a_deletion_never_started_is_not_found(self) -> None:
        post = PostFactory()

        assert look(post).status_code == 404


class TestConfirm:
    def test_a_step_not_waiting_for_the_creator_is_refused(self) -> None:
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)
        confirmed(post, Platform.TIKTOK)
        start(post)

        url = f"/api/v1/posts/{post.pk}/targets/youtube/confirm"
        response = signed_in(post.user).post(url)

        assert response.status_code == 400
        assert PostTarget.objects.get(pk=youtube.pk).status == TargetStatus.PUBLISHED


class TestFailures:
    def test_a_refusal_fails_the_step_and_starting_again_retries_it(
        self, workers, monkeypatch
    ) -> None:
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)
        confirmed(post, Platform.TIKTOK)
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:delete:rejectedByPlatform")
        start(post, workers)
        assert outcomes(look(post))["youtube"] == ("automatic", "failed")
        assert PostTarget.objects.get(pk=youtube.pk).status == TargetStatus.PUBLISHED

        monkeypatch.delenv(FAILURES_VARIABLE)
        response = start(post, workers)

        assert outcomes(response) == {
            "youtube": ("automatic", "pending"),
            "tiktok": ("assisted", "awaitingUser"),
        }
        assert outcomes(look(post))["youtube"] == ("automatic", "removed")
        assert still_there(youtube) == 0

    def test_what_only_the_creator_may_delete_waits_for_them(
        self, workers, monkeypatch
    ) -> None:
        """The sign-in may publish but not delete: asking again never helps."""
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)

        def refuse(*_: Any) -> None:
            raise NotPermittedError

        monkeypatch.setattr(SandboxAdapter, "delete", refuse)
        start(post, workers)
        assert outcomes(look(post))["youtube"] == ("assisted", "awaitingUser")
        assert PostTarget.objects.get(pk=youtube.pk).status == TargetStatus.PUBLISHED

        assert confirm(youtube, workers).status_code == 204

        assert outcomes(look(post))["youtube"] == ("assisted", "removed")
        assert not Post.objects.filter(pk=post.pk).exists()

    def test_network_errors_are_tried_again_then_fail(self, workers, monkeypatch):
        post = PostFactory()
        on_platform(post, Platform.YOUTUBE)
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:delete:network")

        start(post, workers)

        step = DeletionStep.objects.get()
        assert (step.outcome, step.attempts) == ("failed", MAX_ATTEMPTS)

    def test_an_expired_account_fails_the_step(self, workers) -> None:
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)
        youtube.account.refresh_token = None
        youtube.account.sign_in_expires_at = NOW - dt.timedelta(days=1)
        youtube.account.save()

        start(post, workers)

        assert outcomes(look(post))["youtube"] == ("automatic", "failed")
        assert still_there(youtube) == 1

    def test_a_sign_in_the_platform_ended_fails_the_step_and_the_account(
        self, workers
    ) -> None:
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)
        kill("access")

        start(post, workers)

        assert outcomes(look(post))["youtube"] == ("automatic", "failed")
        youtube.account.refresh_from_db()
        assert health_of(youtube.account) == AccountHealth.EXPIRED

    def test_a_stale_access_token_is_renewed_and_the_post_deleted(
        self, workers
    ) -> None:
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)
        youtube.account.refresh_token = "refresh"
        youtube.account.save()
        kill("access")

        start(post, workers)

        assert outcomes(look(post))["youtube"] == ("automatic", "removed")
        assert still_there(youtube) == 0

    @pytest.mark.parametrize("since", ["assisted", "disconnected"])
    def test_without_the_account_that_posted_it_the_creator_deletes_it(
        self, workers, since: str
    ) -> None:
        """No sign-in will ever come back to this post, so trying again never
        helps: it waits for the creator instead of failing."""
        post = PostFactory()
        youtube = on_platform(post, Platform.YOUTUBE)
        if since == "assisted":
            connect(post.user, Platform.YOUTUBE, AccountMode.ASSISTED)
        else:
            youtube.account.delete()

        start(post, workers)

        assert outcomes(look(post))["youtube"] == ("assisted", "awaitingUser")
        assert still_there(youtube) == 1

        assert confirm(youtube, workers).status_code == 204
        assert not Post.objects.filter(pk=post.pk).exists()


class TestWhilePublishing:
    def test_an_upload_is_waited_for_then_deleted(self) -> None:
        post = PostFactory()
        target = on_platform(post, Platform.YOUTUBE, status=TargetStatus.UPLOADING)
        start(post)
        step = DeletionStep.objects.get()

        assert deletion.delete_step(step.pk) is not None
        assert still_there(target) == 1

        PostTarget.objects.filter(pk=target.pk).update(status=TargetStatus.PROCESSING)
        assert deletion.delete_step(step.pk) is None
        assert still_there(target) == 0

    def test_a_target_the_platform_already_removed_needs_nothing(
        self, monkeypatch
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:delete:rejectedByPlatform")
        post = PostFactory()
        target = on_platform(post, Platform.YOUTUBE)
        confirmed(post, Platform.TIKTOK)
        start(post)
        PostTarget.objects.filter(pk=target.pk).update(status=TargetStatus.REMOVED)

        deletion.delete_step(DeletionStep.objects.get(platform="youtube").pk)

        assert outcomes(look(post))["youtube"] == ("automatic", "removed")
