"""Verifying a Google Play purchase (docs/API.md §4.3).

Only the sandbox exists until Phase 3: with BILLING_SANDBOX on (dev and tests,
never production), a token that starts with "sandbox-" stands for a purchase
of one period. Every other token is refused until Google Play's API is wired.
"""

import calendar
import datetime as dt
from dataclasses import dataclass

from django.conf import settings
from django.utils import timezone

from pushit.billing.choices import BillingPeriod
from pushit.billing.plans import PRODUCTS, Plan
from pushit.core.errors import ValidationFailed

SANDBOX_PREFIX = "sandbox-"


@dataclass(frozen=True)
class VerifiedPurchase:
    plan: Plan
    period: BillingPeriod
    expires_at: dt.datetime


def verify_purchase(product_id: str, purchase_token: str) -> VerifiedPurchase:
    product = PRODUCTS.get(product_id)
    if product is None:
        message = "No such product."
        raise ValidationFailed(message, fields={"product_id": ["unknown"]})
    plan, period = product
    if settings.BILLING_SANDBOX and purchase_token.startswith(SANDBOX_PREFIX):
        months = 1 if period == BillingPeriod.MONTHLY else 12
        return VerifiedPurchase(plan, period, add_months(timezone.now(), months))
    message = "Google Play could not verify this purchase."
    raise ValidationFailed(message, fields={"purchase_token": ["unverified"]})


def add_months(moment: dt.datetime, months: int) -> dt.datetime:
    """The same day [months] later, or the month's last day if it is shorter."""
    month_index = moment.month - 1 + months
    year, month = moment.year + month_index // 12, month_index % 12 + 1
    day = min(moment.day, calendar.monthrange(year, month)[1])
    return moment.replace(year=year, month=month, day=day)
