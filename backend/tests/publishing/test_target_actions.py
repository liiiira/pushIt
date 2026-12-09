"""Retry, confirm and snooze (docs/API.md §4.6)."""

import datetime as dt
from typing import Any

import pytest
import time_machine
from rest_framework.test import APIClient

from pushit.activity.choices import ActivityKind
from pushit.activity.models import ActivityItem
from pushit.activity.services import register_device
from pushit.core.choices import AccountMode, Platform
from pushit.platforms.adapter import Credentials, PublishRequest
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.sandbox import SandboxAdapter
from pushit.posts.choices import TargetStatus
from pushit.posts.models import PostTarget
from pushit.publishing.calls import MAX_ATTEMPTS
from pushit.publishing.tasks import tick
from tests.activity.recording_sender import RecordingSender
from tests.contract import assert_shape
from tests.posts.factories import AccountFactory, PostFactory, TargetFactory
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db

NOW = dt.datetime(2026, 12, 6, 12, 0, tzinfo=dt.UTC)


@pytest.fixture(autouse=True)
def _frozen():
    with time_machine.travel(NOW, tick=False):
        yield


@pytest.fixture(autouse=True)
def pushes(settings: Any) -> list:
    settings.PUSH_SENDER = "tests.activity.recording_sender.RecordingSender"
    RecordingSender.sent.clear()
    return RecordingSender.sent


def signed_in(user) -> APIClient:
    api = APIClient()
    api.force_authenticate(user)
    return api


def act(target: PostTarget, action: str, body: dict | None = None, *, as_user=None):
    client = signed_in(as_user or target.post.user)
    url = f"/api/v1/posts/{target.post_id}/targets/{target.platform}/{action}"
    return client.post(url, body or {}, format="json")


def code_of(response) -> tuple[int, str]:
    return response.status_code, response.json()["error"]["code"]


def fresh(target: PostTarget) -> PostTarget:
    return PostTarget.objects.get(pk=target.pk)


def run_tick(django_capture_on_commit_callbacks) -> None:
    with django_capture_on_commit_callbacks(execute=True):
        tick()


def failed(**fields: Any) -> PostTarget:
    return TargetFactory(
        status=TargetStatus.FAILED,
        failure_reason=TargetFailureReason.NETWORK,
        scheduled_at=NOW - dt.timedelta(hours=1),
        **fields,
    )


def sandbox_posts_for(target: PostTarget) -> list[str]:
    return SandboxAdapter(Platform(target.platform))._ids(str(target.pk))


class TestRetry:
    def test_requeues_the_target_now(self) -> None:
        tiktok = {
            "privacy": "everyone",
            "allow_comments": True,
            "allow_duet": False,
            "allow_stitch": False,
            "is_commercial": False,
        }
        post = PostFactory(tiktok=tiktok)
        TargetFactory(
            post=post,
            status=TargetStatus.PUBLISHED,
            url="https://www.youtube.com/shorts/example",
            stats_refreshed_at=NOW,
        )
        target = failed(post=post, platform=Platform.TIKTOK)

        response = act(target, "retry")

        assert response.status_code == 200
        assert_shape(response.json(), "posts_retry.json")
        tiktok_target = response.json()["targets"][1]
        assert (tiktok_target["status"], tiktok_target["failure_reason"]) == (
            "scheduled",
            None,
        )
        retried = fresh(target)
        assert retried.scheduled_at == NOW

    def test_the_next_tick_publishes_it_again(
        self, django_capture_on_commit_callbacks
    ) -> None:
        target = failed(attempts=MAX_ATTEMPTS)
        act(target, "retry")

        run_tick(django_capture_on_commit_callbacks)

        assert fresh(target).status == TargetStatus.PROCESSING
        assert len(sandbox_posts_for(target)) == 1

    def test_a_post_the_platform_has_is_not_published_again(
        self, django_capture_on_commit_callbacks
    ) -> None:
        target = failed(attempts=MAX_ATTEMPTS)
        # The last call's answer was lost: the platform made the post.
        SandboxAdapter(Platform.YOUTUBE).publish(
            Credentials("access", None, None),
            PublishRequest(reference=str(target.pk), video_url="", caption=""),
        )
        act(target, "retry")

        run_tick(django_capture_on_commit_callbacks)

        assert fresh(target).status == TargetStatus.PROCESSING
        assert len(sandbox_posts_for(target)) == 1

    def test_a_reconnected_account_is_used(self) -> None:
        target = failed(account=None)
        account = AccountFactory(user=target.post.user, platform=Platform.YOUTUBE)

        response = act(target, "retry")

        assert response.json()["targets"][0]["account_id"] == str(account.pk)

    def test_a_target_that_has_not_failed_is_refused(self) -> None:
        target = TargetFactory(status=TargetStatus.PUBLISHED)

        assert code_of(act(target, "retry")) == (400, "validation")

    @pytest.mark.parametrize("account", ["expired", "missing"])
    def test_without_a_working_account_it_is_refused(self, account: str) -> None:
        if account == "missing":
            target = failed(account=None)
        else:
            post = PostFactory()
            target = failed(
                post=post,
                account=AccountFactory(
                    user=post.user,
                    refresh_token=None,
                    sign_in_expires_at=NOW - dt.timedelta(days=1),
                ),
            )

        assert code_of(act(target, "retry")) == (400, "validation")
        assert fresh(target).status == TargetStatus.FAILED


class TestConfirm:
    def test_the_creator_posted_it(
        self, pushes, django_capture_on_commit_callbacks
    ) -> None:
        post = PostFactory()
        account = AccountFactory(
            user=post.user, platform=Platform.INSTAGRAM, mode=AccountMode.ASSISTED
        )
        target = TargetFactory(
            post=post,
            platform=Platform.INSTAGRAM,
            account=account,
            status=TargetStatus.AWAITING_USER,
        )
        register_device(post.user, "phone")
        later = NOW + dt.timedelta(minutes=1)

        with (
            time_machine.travel(later, tick=False),
            django_capture_on_commit_callbacks(execute=True),
        ):
            response = act(target, "confirm")

        assert response.status_code == 204
        confirmed = fresh(target)
        assert (confirmed.status, confirmed.url) == (TargetStatus.PUBLISHED, "")
        assert confirmed.post.updated_at == later
        assert list(
            ActivityItem.objects.values_list("kind", "platform", "post_title")
        ) == [(ActivityKind.ASSISTED_CONFIRMED, "instagram", "Studio tour, part 2")]
        assert [data["kind"] for _, data in pushes] == ["assistedConfirmed"]

    def test_it_is_not_counted_again_as_published(
        self, django_capture_on_commit_callbacks
    ) -> None:
        post = PostFactory()
        assisted = AccountFactory(
            user=post.user, platform=Platform.INSTAGRAM, mode=AccountMode.ASSISTED
        )
        instagram = TargetFactory(
            post=post, platform=Platform.INSTAGRAM, account=assisted
        )
        TargetFactory(post=post)
        run_tick(django_capture_on_commit_callbacks)
        act(instagram, "confirm")

        run_tick(django_capture_on_commit_callbacks)

        published = ActivityItem.objects.filter(kind=ActivityKind.PUBLISHED)
        assert list(published.values_list("platform_count", flat=True)) == [1]

    def test_a_target_still_scheduled_can_be_confirmed(self) -> None:
        target = TargetFactory(scheduled_at=NOW + dt.timedelta(hours=1))

        assert act(target, "confirm").status_code == 204
        assert fresh(target).status == TargetStatus.PUBLISHED

    @pytest.mark.parametrize(
        "status", [TargetStatus.FAILED, TargetStatus.UPLOADING, TargetStatus.PUBLISHED]
    )
    def test_any_other_target_is_refused(self, status: TargetStatus) -> None:
        target = TargetFactory(status=status)

        response = act(target, "confirm")

        assert code_of(response) == (400, "validation")
        assert response.json()["error"]["fields"] == {"status": ["notWaiting"]}
        assert not ActivityItem.objects.exists()


class TestSnooze:
    @pytest.mark.parametrize(
        "status", [TargetStatus.AWAITING_USER, TargetStatus.SCHEDULED]
    )
    def test_the_target_waits_again(self, status: TargetStatus) -> None:
        target = TargetFactory(status=status)

        response = act(target, "snooze", {"delay_ms": 15 * 60 * 1000})

        assert response.status_code == 204
        snoozed = fresh(target)
        assert snoozed.status == TargetStatus.SCHEDULED
        assert snoozed.scheduled_at == NOW + dt.timedelta(minutes=15)

    @pytest.mark.parametrize("delay_ms", [0, -1, None])
    def test_a_delay_must_be_given_and_positive(self, delay_ms) -> None:
        target = TargetFactory(status=TargetStatus.AWAITING_USER)
        body = {} if delay_ms is None else {"delay_ms": delay_ms}

        assert code_of(act(target, "snooze", body)) == (400, "validation")

    def test_a_target_on_its_way_is_refused(self) -> None:
        target = TargetFactory(status=TargetStatus.PROCESSING)

        response = act(target, "snooze", {"delay_ms": 60_000})

        assert code_of(response) == (400, "validation")
        assert response.json()["error"]["fields"] == {"status": ["notWaiting"]}


@pytest.mark.parametrize("action", ["retry", "confirm", "snooze"])
class TestNotFound:
    def test_a_post_of_someone_else(self, action: str) -> None:
        target = failed()

        response = act(target, action, {"delay_ms": 1}, as_user=UserFactory())

        assert code_of(response) == (404, "not_found")
        assert fresh(target).status == TargetStatus.FAILED

    @pytest.mark.parametrize("platform", ["tiktok", "myspace"])
    def test_a_platform_the_post_is_not_on(self, action: str, platform: str) -> None:
        target = failed()
        client = signed_in(target.post.user)
        url = f"/api/v1/posts/{target.post_id}/targets/{platform}/{action}"

        response = client.post(url, {"delay_ms": 1}, format="json")

        assert code_of(response) == (404, "not_found")

    def test_a_draft(self, action: str) -> None:
        target = TargetFactory(
            post=PostFactory(is_draft=True), status=TargetStatus.FAILED
        )

        assert act(target, action, {"delay_ms": 1}).status_code in (400, 404)
        assert fresh(target).status == TargetStatus.FAILED
