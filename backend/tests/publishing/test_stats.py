"""Statistics and removed posts (spec F12, F8; docs/BACKEND.md §5)."""

import datetime as dt
from collections.abc import Callable
from typing import Any, ClassVar

import pytest
import time_machine
from django.conf import settings as django_settings

from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import health_of
from pushit.core.choices import Platform
from pushit.platforms.adapter import Credentials, PublishRequest
from pushit.platforms.sandbox import FAILURES_VARIABLE, SandboxAdapter
from pushit.posts.choices import TargetStatus
from pushit.posts.models import PostTarget
from pushit.publishing import stats
from pushit.publishing.tasks import refresh_all_stats
from tests.platforms.dead_tokens import kill
from tests.posts.factories import AccountFactory, PostFactory, TargetFactory

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("frozen")]

NOW = dt.datetime(2026, 12, 6, 12, 0, tzinfo=dt.UTC)
SANDBOX_CREDENTIALS = Credentials("access", None, None)


def published(
    *,
    published_ago: dt.timedelta,
    refreshed_ago: dt.timedelta | None = None,
    **fields: Any,
) -> PostTarget:
    """A target the sandbox published, as the tick leaves it, saved then."""
    with time_machine.travel(NOW - published_ago, tick=False):
        target = TargetFactory(
            status=TargetStatus.PUBLISHED,
            scheduled_at=NOW - published_ago,
            published_at=NOW - published_ago,
            stats_refreshed_at=None if refreshed_ago is None else NOW - refreshed_ago,
            **fields,
        )
    remote = SandboxAdapter(Platform(target.platform)).publish(
        SANDBOX_CREDENTIALS,
        PublishRequest(reference=str(target.pk), video_url="", caption=""),
    )
    PostTarget.objects.filter(pk=target.pk).update(remote_id=remote.post_id)
    return PostTarget.objects.get(pk=target.pk)


def fresh(target: PostTarget) -> PostTarget:
    return PostTarget.objects.get(pk=target.pk)


def refreshed(target: PostTarget) -> bool:
    return fresh(target).stats_refreshed_at == NOW


def test_a_new_post_gets_its_numbers() -> None:
    target = published(published_ago=dt.timedelta(minutes=30))
    expected = SandboxAdapter(Platform.YOUTUBE).stats(
        SANDBOX_CREDENTIALS, target.remote_id
    )

    refresh_all_stats()

    numbers = fresh(target)
    assert (numbers.views, numbers.likes, numbers.comments) == (
        expected.views,
        expected.likes,
        expected.comments,
    )
    assert numbers.stats_refreshed_at == NOW
    assert numbers.post.updated_at == NOW


@pytest.mark.parametrize(
    ("published_ago", "refreshed_ago", "due"),
    [
        (dt.timedelta(days=2), dt.timedelta(hours=3), False),
        (dt.timedelta(days=2), dt.timedelta(hours=4), True),
        (dt.timedelta(days=8), dt.timedelta(hours=23), False),
        (dt.timedelta(days=8), dt.timedelta(hours=24), True),
    ],
)
def test_every_few_hours_in_the_first_week_then_daily(
    published_ago: dt.timedelta, refreshed_ago: dt.timedelta, due: bool
) -> None:
    target = published(published_ago=published_ago, refreshed_ago=refreshed_ago)

    refresh_all_stats()

    assert refreshed(target) is due


def test_a_tiktok_post_is_never_asked_for_numbers() -> None:
    target = published(published_ago=dt.timedelta(minutes=5), platform=Platform.TIKTOK)

    assert not stats.first_stats_due(target.pk)
    refresh_all_stats()
    assert fresh(target).stats_refreshed_at is None


def test_a_confirmed_target_has_no_numbers_to_fetch() -> None:
    target = TargetFactory(status=TargetStatus.PUBLISHED, published_at=NOW)

    refresh_all_stats()

    assert fresh(target).stats_refreshed_at is None


def confirmed() -> None:
    TargetFactory(status=TargetStatus.PUBLISHED, published_at=NOW)


def signed_out() -> None:
    post = PostFactory()
    account = AccountFactory(
        user=post.user,
        refresh_token=None,
        sign_in_expires_at=NOW - dt.timedelta(days=1),
    )
    published(published_ago=dt.timedelta(days=1), post=post, account=account)


def disconnected() -> None:
    published(published_ago=dt.timedelta(days=1), account=None)


def on_tiktok() -> None:
    """TikTok's API gives no numbers."""
    published(published_ago=dt.timedelta(days=1), platform=Platform.TIKTOK)


@pytest.mark.parametrize(
    "never_refreshed", [confirmed, signed_out, disconnected, on_tiktok]
)
def test_targets_that_cannot_be_asked_never_take_a_place_in_the_batch(
    monkeypatch: pytest.MonkeyPatch, never_refreshed
) -> None:
    monkeypatch.setattr(stats, "BATCH", 1)
    never_refreshed()
    target = published(
        published_ago=dt.timedelta(days=1), refreshed_ago=dt.timedelta(hours=5)
    )

    refresh_all_stats()

    assert refreshed(target)


def test_a_post_deleted_on_the_platform_is_marked_removed() -> None:
    target = published(published_ago=dt.timedelta(days=1))
    SandboxAdapter(Platform.YOUTUBE).delete(SANDBOX_CREDENTIALS, target.remote_id)

    refresh_all_stats()

    removed = fresh(target)
    assert removed.status == TargetStatus.REMOVED
    assert removed.post.updated_at == NOW


def test_unchanged_numbers_do_not_mark_the_post_changed() -> None:
    target = published(published_ago=dt.timedelta(days=1))
    refresh_all_stats()
    later = NOW + dt.timedelta(hours=5)

    with time_machine.travel(later, tick=False):
        refresh_all_stats()

    again = fresh(target)
    assert again.stats_refreshed_at == later
    assert again.post.updated_at == NOW


@pytest.mark.parametrize("failure", ["youtube:stats:network", "youtube:status:network"])
def test_a_platform_that_cannot_answer_is_asked_next_time(
    monkeypatch: pytest.MonkeyPatch, failure: str
) -> None:
    target = published(published_ago=dt.timedelta(days=1))
    monkeypatch.setenv(FAILURES_VARIABLE, failure)

    refresh_all_stats()

    unchanged = fresh(target)
    assert (unchanged.status, unchanged.stats_refreshed_at) == (
        TargetStatus.PUBLISHED,
        None,
    )


def on_an_account(**fields: Any) -> PostTarget:
    account = AccountFactory(sign_in_expires_at=None, **fields)
    return published(
        published_ago=dt.timedelta(days=1), post__user=account.user, account=account
    )


def test_a_sign_in_the_platform_ended_is_never_asked_again() -> None:
    target = on_an_account(refresh_token="refresh")
    kill("access", "refresh")

    refresh_all_stats()

    kept = fresh(target)
    assert (kept.status, kept.stats_refreshed_at) == (TargetStatus.PUBLISHED, None)
    assert health_of(kept.account) == AccountHealth.EXPIRED
    assert stats.stats_due() == []


def test_a_sign_in_that_renews_gives_its_numbers_next_time() -> None:
    target = on_an_account(refresh_token="refresh")
    kill("access")

    refresh_all_stats()
    assert not refreshed(target)

    refresh_all_stats()
    assert refreshed(target)


def test_an_expired_account_is_skipped() -> None:
    post = PostFactory()
    account = AccountFactory(
        user=post.user,
        refresh_token=None,
        sign_in_expires_at=NOW - dt.timedelta(days=1),
    )
    target = published(published_ago=dt.timedelta(days=1), post=post, account=account)

    refresh_all_stats()

    assert fresh(target).stats_refreshed_at is None


class _Spy(SandboxAdapter):
    """The sandbox, noting each call; on_stats runs inside the stats call."""

    calls: ClassVar[list[str]] = []
    on_stats: ClassVar[Callable[[], None]] = staticmethod(lambda: None)

    def status(self, credentials, post_id):
        self.calls.append("status")
        return super().status(credentials, post_id)

    def stats(self, credentials, post_id):
        self.calls.append("stats")
        self.on_stats()
        return super().stats(credentials, post_id)


@pytest.fixture
def spy(monkeypatch: pytest.MonkeyPatch) -> type[_Spy]:
    _Spy.calls = []
    _Spy.on_stats = staticmethod(lambda: None)
    monkeypatch.setattr(stats, "adapter_for", _Spy)
    return _Spy


@pytest.mark.parametrize(
    "fields",
    [{"status": TargetStatus.FAILED}, {"remote_id": ""}],
    ids=["not published", "no post on the platform"],
)
def test_a_target_with_nothing_to_ask_is_not_asked(spy, fields: dict) -> None:
    target = published(published_ago=dt.timedelta(days=1))
    PostTarget.objects.filter(pk=target.pk).update(**fields)

    stats.refresh_stats(target.pk)

    assert spy.calls == []
    assert fresh(target).stats_refreshed_at is None


def test_a_sign_in_that_ended_since_it_was_queued_is_not_asked(spy) -> None:
    target = published(published_ago=dt.timedelta(days=1))
    ConnectedAccount.objects.filter(pk=target.account_id).update(
        refresh_token=None, sign_in_expires_at=NOW - dt.timedelta(minutes=1)
    )

    stats.refresh_stats(target.pk)

    assert spy.calls == []
    assert fresh(target).stats_refreshed_at is None


def test_a_target_removed_while_the_platform_answers_keeps_its_state(spy) -> None:
    target = published(published_ago=dt.timedelta(days=1))
    spy.on_stats = staticmethod(
        lambda: PostTarget.objects.filter(pk=target.pk).update(
            status=TargetStatus.REMOVED
        )
    )

    stats.refresh_stats(target.pk)

    assert spy.calls == ["status", "stats"]
    after = fresh(target)
    assert (after.status, after.stats_refreshed_at) == (TargetStatus.REMOVED, None)


def test_stats_are_looked_at_every_hour() -> None:
    entry = django_settings.CELERY_BEAT_SCHEDULE["publishing-refresh-stats"]

    assert entry["task"] == "pushit.publishing.tasks.refresh_all_stats"
    assert entry["schedule"] == dt.timedelta(hours=1)
