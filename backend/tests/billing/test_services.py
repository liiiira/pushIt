import datetime as dt
import threading

import pytest
import time_machine
from django.db import connection

from pushit.billing.choices import PlanTier
from pushit.billing.models import MonthlyUsage, Subscription
from pushit.billing.services import consume_post, entitlements_for, release_post
from pushit.core.errors import LimitReached
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 11, 12, 14, 48, tzinfo=dt.UTC)


def posts_this_month(user) -> int:
    return sum(MonthlyUsage.objects.filter(user=user).values_list("posts", flat=True))


@pytest.mark.django_db
def test_a_user_without_a_subscription_is_on_free() -> None:
    assert entitlements_for(UserFactory()).tier == PlanTier.FREE


@pytest.mark.django_db
def test_entitlements_follow_the_subscription() -> None:
    user = UserFactory()
    Subscription.objects.create(user=user, tier=PlanTier.PRO)

    plan = entitlements_for(user)

    assert plan.tier == PlanTier.PRO
    assert plan.monthly_post_limit is None


@pytest.mark.django_db
@time_machine.travel(NOW, tick=False)
def test_consume_counts_the_videos_of_the_month() -> None:
    user = UserFactory()

    consume_post(user)
    consume_post(user)

    assert posts_this_month(user) == 2


@pytest.mark.django_db
@time_machine.travel(NOW, tick=False)
def test_free_stops_at_ten_videos_and_counts_nothing_more() -> None:
    user = UserFactory()
    for _ in range(10):
        consume_post(user)

    with pytest.raises(LimitReached):
        consume_post(user)

    assert posts_this_month(user) == 10


@pytest.mark.django_db
@time_machine.travel(NOW, tick=False)
def test_paid_plans_have_no_monthly_limit() -> None:
    user = UserFactory()
    Subscription.objects.create(user=user, tier=PlanTier.STUDIO)

    for _ in range(25):
        consume_post(user)

    assert posts_this_month(user) == 25


@pytest.mark.django_db
@time_machine.travel(NOW, tick=False)
def test_release_gives_one_back_and_never_goes_below_zero() -> None:
    user = UserFactory()
    consume_post(user)

    release_post(user)
    release_post(user)

    assert posts_this_month(user) == 0


@pytest.mark.django_db
def test_the_month_is_the_users_own() -> None:
    user = UserFactory(time_zone="Africa/Algiers")  # UTC+1
    for _ in range(10):
        with time_machine.travel(dt.datetime(2026, 11, 30, 12, 0, tzinfo=dt.UTC)):
            consume_post(user)

    # 23:30 UTC on 30 Nov is already 1 Dec in Algiers: a new month, a new count.
    with time_machine.travel(dt.datetime(2026, 11, 30, 23, 30, tzinfo=dt.UTC)):
        consume_post(user)

    months = MonthlyUsage.objects.filter(user=user).order_by("month")
    assert [(u.month, u.posts) for u in months] == [
        (dt.date(2026, 11, 1), 10),
        (dt.date(2026, 12, 1), 1),
    ]


@pytest.mark.django_db(transaction=True)
@time_machine.travel(NOW, tick=False)
def test_two_requests_at_the_limit_cannot_both_pass() -> None:
    user = UserFactory()
    for _ in range(9):
        consume_post(user)
    outcomes: list[str] = []
    start = threading.Barrier(2)

    def schedule() -> None:
        start.wait()
        try:
            consume_post(user)
            outcomes.append("ok")
        except LimitReached:
            outcomes.append("limit")
        finally:
            connection.close()

    threads = [threading.Thread(target=schedule) for _ in range(2)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()

    assert sorted(outcomes) == ["limit", "ok"]
    assert posts_this_month(user) == 10
