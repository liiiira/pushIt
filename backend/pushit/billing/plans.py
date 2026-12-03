"""The plan catalogue (spec §7.1), twin of lib/domain/rules/plans.dart.

docs/api/cases/plans.json keeps both sides equal.
"""

from dataclasses import asdict, dataclass

from django.db import models


class PlanTier(models.TextChoices):
    """lib/domain/enums/plan_tier.dart."""

    FREE = "free"
    PRO = "pro"
    STUDIO = "studio"


class BillingPeriod(models.TextChoices):
    """lib/domain/enums/billing_period.dart."""

    MONTHLY = "monthly"
    YEARLY = "yearly"


@dataclass(frozen=True)
class Plan:
    tier: str
    monthly_price_usd: int
    yearly_price_usd: int
    account_limit: int
    monthly_post_limit: int | None  # None: unlimited
    has_statistics: bool
    has_x: bool
    has_caption_variants: bool

    def as_json(self) -> dict:
        return asdict(self)


FREE = Plan(PlanTier.FREE, 0, 0, 3, 10, False, False, False)
PRO = Plan(PlanTier.PRO, 6, 48, 10, None, True, True, True)
STUDIO = Plan(PlanTier.STUDIO, 15, 120, 30, None, True, True, True)  # several brands

ALL_PLANS = (FREE, PRO, STUDIO)
_BY_TIER = {plan.tier: plan for plan in ALL_PLANS}


def plan_for(tier: str) -> Plan:
    return _BY_TIER[tier]


def is_account_limit_reached(plan: Plan, *, connected_accounts: int) -> bool:
    return connected_accounts >= plan.account_limit


def is_post_limit_reached(plan: Plan, *, posts_this_month: int) -> bool:
    limit = plan.monthly_post_limit
    return limit is not None and posts_this_month >= limit


# What each Google Play product buys (docs/api/cases/products.json).
PRODUCTS: dict[str, tuple[Plan, BillingPeriod]] = {
    "pushit_pro_monthly": (PRO, BillingPeriod.MONTHLY),
    "pushit_pro_yearly": (PRO, BillingPeriod.YEARLY),
    "pushit_studio_monthly": (STUDIO, BillingPeriod.MONTHLY),
    "pushit_studio_yearly": (STUDIO, BillingPeriod.YEARLY),
}
