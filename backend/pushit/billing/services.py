"""Billing's seam for other apps (docs/PLAN.md §Cross-agent seams)."""

import datetime as dt
from dataclasses import dataclass
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from django.db import IntegrityError, transaction
from django.utils import timezone

from pushit.billing.models import MonthlyUsage, Purchase, Subscription
from pushit.billing.plans import (
    FREE,
    BillingPeriod,
    Plan,
    PlanTier,
    is_post_limit_reached,
    plan_for,
)
from pushit.billing.play import verify_purchase
from pushit.core.errors import LimitReached, ValidationFailed
from pushit.users.models import User

# A paid plan still counts this long after its renewal date, while a late
# renewal arrives (docs/API.md §4.3).
GRACE = dt.timedelta(days=3)


@dataclass(frozen=True)
class CurrentSubscription:
    """What GET subscription answers: Free has no period and no renewal."""

    plan: Plan
    period: BillingPeriod | None = None
    renews_on: dt.date | None = None


@dataclass(frozen=True)
class Usage:
    posts_this_month: int
    connected_accounts: int
    resets_on: dt.date


def entitlements_for(user: User) -> Plan:
    """The user's plan: its limits and the features it includes."""
    return subscription_of(user).plan


def subscription_of(user: User) -> CurrentSubscription:
    """The plan in force: a paid plan lapses 3 days after an unrenewed
    renewal date. One with no renewal date (granted by hand) never does."""
    subscription = Subscription.objects.filter(user=user).first()
    if subscription is None or subscription.tier == PlanTier.FREE:
        return CurrentSubscription(FREE)
    renews_on = subscription.renews_on
    if renews_on is not None and _today_of(user) > renews_on + GRACE:
        return CurrentSubscription(FREE)
    period = BillingPeriod(subscription.period) if subscription.period else None
    return CurrentSubscription(plan_for(subscription.tier), period, renews_on)


def record_purchase(
    user: User, product_id: str, purchase_token: str
) -> CurrentSubscription:
    """Verifies a purchase and starts, renews or restores its plan.

    The same token again, from the same creator, restores the plan. From
    anyone else it is refused.
    """
    verified = verify_purchase(product_id, purchase_token)
    taken = ValidationFailed(
        "This purchase belongs to another account.",
        fields={"purchase_token": ["taken"]},
    )
    with transaction.atomic():
        purchase = (
            Purchase.objects.select_for_update()
            .filter(purchase_token=purchase_token)
            .first()
        )
        if purchase is not None and purchase.user_id != user.pk:
            raise taken
        if purchase is None:
            try:
                with transaction.atomic():
                    Purchase.objects.create(
                        user=user,
                        product_id=product_id,
                        purchase_token=purchase_token,
                        expires_at=verified.expires_at,
                    )
            except IntegrityError as error:
                # Another creator recorded it a moment before.
                raise taken from error
        Subscription.objects.update_or_create(
            user=user,
            defaults={
                "tier": verified.plan.tier,
                "period": verified.period,
                "renews_on": timezone.localtime(
                    verified.expires_at, _zone_of(user)
                ).date(),
            },
        )
    return subscription_of(user)


def usage_of(user: User) -> Usage:
    """This month's videos, in the user's time zone, and every connected
    account, expired ones included, as the account limit counts them."""
    month = month_of(user)
    posts = (
        MonthlyUsage.objects.filter(user=user, month=month)
        .values_list("posts", flat=True)
        .first()
    )
    next_month = (month + dt.timedelta(days=32)).replace(day=1)
    return Usage(
        posts_this_month=posts or 0,
        connected_accounts=user.connected_accounts.count(),
        resets_on=next_month,
    )


def consume_post(user: User) -> None:
    """Counts one scheduled video this month, or raises LimitReached.

    Call it inside the transaction that schedules the post. The month's row is
    locked, so two requests at the limit cannot both pass.
    """
    plan = entitlements_for(user)
    with transaction.atomic():
        usage = _locked_usage(user)
        if is_post_limit_reached(plan, posts_this_month=usage.posts):
            message = "The plan's videos for this month are used up."
            raise LimitReached(message)
        usage.posts += 1
        usage.save(update_fields=["posts", "updated_at"])


def release_post(user: User) -> None:
    """Gives one video of this month back (a cancelled post), never below zero."""
    with transaction.atomic():
        usage = _locked_usage(user)
        if usage.posts:
            usage.posts -= 1
            usage.save(update_fields=["posts", "updated_at"])


def month_of(user: User, now: dt.datetime | None = None) -> dt.date:
    """The first day of the current month in the user's time zone."""
    local = timezone.localtime(now or timezone.now(), _zone_of(user))
    return local.date().replace(day=1)


def _today_of(user: User) -> dt.date:
    return timezone.localtime(timezone.now(), _zone_of(user)).date()


def _locked_usage(user: User) -> MonthlyUsage:
    usage, _ = MonthlyUsage.objects.select_for_update().get_or_create(
        user=user, month=month_of(user)
    )
    return usage


def _zone_of(user: User) -> ZoneInfo:
    try:
        return ZoneInfo(user.time_zone)
    except (ZoneInfoNotFoundError, ValueError):
        return ZoneInfo("UTC")
