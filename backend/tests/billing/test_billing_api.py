import datetime as dt
import json
from pathlib import Path
from typing import Any

import pytest
import time_machine
from rest_framework.test import APIClient

from pushit.accounts.models import ConnectedAccount
from pushit.billing.choices import PlanTier
from pushit.billing.models import Purchase, Subscription
from pushit.billing.plans import PRODUCTS
from pushit.billing.services import consume_post, entitlements_for
from pushit.core.choices import AccountMode, Platform
from tests.clients import signed_in
from tests.contract import assert_shape
from tests.production import start_production
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 11, 12, 14, 48, tzinfo=dt.UTC)
CASES = Path(__file__).resolve().parents[3] / "docs/api/cases"

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("frozen")]


@pytest.fixture(autouse=True)
def _sandbox(settings: Any) -> None:
    settings.BILLING_SANDBOX = True


@pytest.fixture
def user():
    return UserFactory(time_zone="Africa/Algiers")


SANDBOX_TOKEN = "sandbox-1"


def buy(
    client: APIClient,
    product_id: str = "pushit_pro_monthly",
    token: str = SANDBOX_TOKEN,
):
    return client.post(
        "/api/v1/billing/purchases",
        {"product_id": product_id, "purchase_token": token},
        format="json",
    )


def cases(name: str) -> dict:
    return json.loads((CASES / name).read_text())


def test_every_product_buys_the_plan_the_shared_cases_name() -> None:
    expected = {
        case["product_id"]: (case["tier"], case["period"])
        for case in cases("products.json")["products"]
    }

    assert {
        pid: (plan.tier, period) for pid, (plan, period) in PRODUCTS.items()
    } == expected


class TestPlans:
    def test_lists_the_plans_of_the_shared_cases(self, client) -> None:
        response = client.get("/api/v1/plans")

        assert response.status_code == 200
        assert response.json() == cases("plans.json")["plans"]


class TestSubscription:
    def test_free_has_no_period_and_no_renewal(self, client) -> None:
        body = client.get("/api/v1/subscription").json()

        assert body["plan"]["tier"] == "free"
        assert (body["period"], body["renews_on"]) == (None, None)

    def test_needs_a_signed_in_user(self) -> None:
        assert APIClient().get("/api/v1/subscription").status_code == 401


class TestPurchases:
    def test_a_sandbox_purchase_starts_the_plan_for_one_period(
        self, client, user
    ) -> None:
        response = buy(client, "pushit_pro_monthly")

        assert response.status_code == 201
        assert_shape(response.json(), "billing_subscription.json")
        assert response.json()["plan"]["tier"] == "pro"
        assert response.json()["period"] == "monthly"
        assert response.json()["renews_on"] == "2026-12-12"
        assert entitlements_for(user).tier == PlanTier.PRO
        assert client.get("/api/v1/subscription").json() == response.json()

    def test_yearly_renews_a_year_later(self, client) -> None:
        assert buy(client, "pushit_studio_yearly").json()["renews_on"] == "2027-11-12"

    def test_an_unknown_product_is_invalid(self, client) -> None:
        response = buy(client, "pushit_gold_monthly")

        assert response.status_code == 400
        assert list(response.json()["error"]["fields"]) == ["product_id"]

    def test_a_token_google_play_has_not_verified_is_invalid(
        self, client, user
    ) -> None:
        response = buy(client, token="GPA.1234-5678")

        assert response.status_code == 400
        assert list(response.json()["error"]["fields"]) == ["purchase_token"]
        assert entitlements_for(user).tier == PlanTier.FREE

    def test_without_the_sandbox_a_test_token_is_refused(
        self, client, settings: Any
    ) -> None:
        settings.BILLING_SANDBOX = False

        assert buy(client).status_code == 400

    def test_a_token_works_for_one_creator_only(self, client) -> None:
        assert buy(client, token="sandbox-shared").status_code == 201
        someone = signed_in(UserFactory())

        refused = buy(someone, token="sandbox-shared")

        assert refused.status_code == 400
        assert list(refused.json()["error"]["fields"]) == ["purchase_token"]
        assert Purchase.objects.count() == 1

    def test_a_token_someone_recorded_meanwhile_is_taken(
        self, client, user, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """Recorded between this request's look and its own record."""
        assert buy(signed_in(UserFactory()), token="sandbox-race").status_code == 201
        monkeypatch.setattr(
            Purchase.objects, "select_for_update", Purchase.objects.none
        )

        refused = buy(client, token="sandbox-race")

        assert refused.status_code == 400
        assert refused.json()["error"]["fields"] == {"purchase_token": ["taken"]}
        assert entitlements_for(user).tier == PlanTier.FREE

    def test_the_same_token_again_restores_the_plan(self, client, user) -> None:
        buy(client, token="sandbox-mine")

        again = buy(client, token="sandbox-mine")

        assert again.status_code == 201
        assert Purchase.objects.count() == 1


class TestLapsing:
    def test_a_paid_plan_counts_three_days_past_its_renewal(self, client, user) -> None:
        buy(client, "pushit_pro_monthly")

        with time_machine.travel(
            dt.datetime(2026, 12, 15, 12, tzinfo=dt.UTC), tick=False
        ):
            assert entitlements_for(user).tier == PlanTier.PRO
        with time_machine.travel(
            dt.datetime(2026, 12, 16, 12, tzinfo=dt.UTC), tick=False
        ):
            assert entitlements_for(user).tier == PlanTier.FREE
            body = client.get("/api/v1/subscription").json()
            assert (body["plan"]["tier"], body["period"], body["renews_on"]) == (
                "free",
                None,
                None,
            )

    def test_a_plan_without_a_renewal_date_never_lapses(self, user) -> None:
        Subscription.objects.create(user=user, tier=PlanTier.PRO)

        with time_machine.travel(NOW + dt.timedelta(days=400), tick=False):
            assert entitlements_for(user).tier == PlanTier.PRO


class TestUsage:
    def test_counts_this_month_in_the_creators_time_zone(self, client, user) -> None:
        consume_post(user)
        consume_post(user)
        ConnectedAccount.objects.create(
            user=user,
            platform=Platform.YOUTUBE,
            mode=AccountMode.AUTOMATIC,
            sign_in_expires_at=NOW - dt.timedelta(days=1),
        )
        ConnectedAccount.objects.create(
            user=user, platform=Platform.TIKTOK, mode=AccountMode.ASSISTED
        )

        response = client.get("/api/v1/usage")

        assert response.status_code == 200
        assert_shape(response.json(), "billing_usage.json")
        assert response.json() == {
            "posts_this_month": 2,
            "connected_accounts": 2,
            "resets_on": "2026-12-01",
        }

    def test_the_month_turns_at_the_creators_midnight(self, client) -> None:
        # 23:30 UTC on 30 November is 00:30 on 1 December in Algiers.
        with time_machine.travel(
            dt.datetime(2026, 11, 30, 23, 30, tzinfo=dt.UTC), tick=False
        ):
            assert client.get("/api/v1/usage").json()["resets_on"] == "2027-01-01"


def test_production_refuses_the_sandbox() -> None:
    result = start_production(BILLING_SANDBOX="true")

    assert "BILLING_SANDBOX" in result.stderr
