"""Billing's seam for other apps (docs/PLAN.md §Cross-agent seams)."""

import datetime as dt
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from django.db import transaction
from django.utils import timezone

from pushit.billing.models import MonthlyUsage, Subscription
from pushit.billing.plans import FREE, Plan, is_post_limit_reached, plan_for
from pushit.core.errors import LimitReached
from pushit.users.models import User


def entitlements_for(user: User) -> Plan:
    """The user's plan: its limits and the features it includes."""
    subscription = Subscription.objects.filter(user=user).first()
    return plan_for(subscription.tier) if subscription else FREE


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
