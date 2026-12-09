import pytest

from pushit.billing.choices import BillingPeriod, PlanTier
from pushit.billing.plans import (
    is_account_limit_reached,
    is_post_limit_reached,
    plan_for,
)
from tests.contract import case_file, plan_json
from tests.dart_enums import dart_enum_names

CASES = case_file("plans.json")


def test_tiers_and_periods_match_the_app_enums() -> None:
    assert PlanTier.values == dart_enum_names("plan_tier.dart")
    assert BillingPeriod.values == dart_enum_names("billing_period.dart")


@pytest.mark.parametrize("expected", CASES["plans"], ids=lambda c: c["tier"])
def test_plan_catalogue_matches_the_shared_cases(expected: dict) -> None:
    assert plan_json(plan_for(PlanTier(expected["tier"]))) == expected


@pytest.mark.parametrize("case", CASES["account_limit_reached"])
def test_account_limit(case: dict) -> None:
    plan = plan_for(PlanTier(case["tier"]))

    assert (
        is_account_limit_reached(plan, connected_accounts=case["connected_accounts"])
        is case["reached"]
    )


@pytest.mark.parametrize("case", CASES["post_limit_reached"])
def test_post_limit(case: dict) -> None:
    plan = plan_for(PlanTier(case["tier"]))

    assert (
        is_post_limit_reached(plan, posts_this_month=case["posts_this_month"])
        is case["reached"]
    )
