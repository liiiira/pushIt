"""Billing's seam for other apps (docs/PLAN.md §Cross-agent seams)."""

import datetime as dt
import secrets
import unicodedata
from dataclasses import dataclass
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from django.db import IntegrityError, transaction
from django.utils import timezone

from pushit.billing.models import (
    MonthlyUsage,
    Purchase,
    Referral,
    ReferralCode,
    Subscription,
)
from pushit.billing.plans import (
    FREE,
    PRO,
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

# What one verified referral gives each of the two creators.
REFERRAL_CREDIT = dt.timedelta(days=30)

# No 0, O, 1 or I: a code is read aloud and typed by hand.
_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
_CODE_ATTEMPTS = 10
# The code starts with up to 4 letters of the name, if it has at least 2.
_PREFIX_MIN, _PREFIX_MAX = 2, 4


@dataclass(frozen=True)
class CurrentSubscription:
    """What GET subscription answers: Free has no period and no renewal."""

    plan: Plan
    period: BillingPeriod | None = None
    renews_on: dt.date | None = None


@dataclass(frozen=True)
class ReferralSummary:
    code: str
    joined_count: int
    months_earned: int


@dataclass(frozen=True)
class Usage:
    posts_this_month: int
    connected_accounts: int
    resets_on: dt.date


def entitlements_for(user: User) -> Plan:
    """The user's plan: its limits and the features it includes."""
    return subscription_of(user).plan


def subscription_of(user: User) -> CurrentSubscription:
    """The plan in force: a paid plan, then a referral credit, then Free.

    A paid plan lapses 3 days after an unrenewed renewal date; one with no
    renewal date (granted by hand) never does. A credit shows as Pro with no
    period, renewing on the day it ends.
    """
    subscription = Subscription.objects.filter(user=user).first()
    if subscription is None:
        return CurrentSubscription(FREE)
    today = _today_of(user)
    renews_on = subscription.renews_on
    if subscription.tier != PlanTier.FREE and (
        renews_on is None or today <= renews_on + GRACE
    ):
        period = BillingPeriod(subscription.period) if subscription.period else None
        return CurrentSubscription(plan_for(subscription.tier), period, renews_on)
    credit_ends_on = subscription.credit_ends_on
    if credit_ends_on is not None and today < credit_ends_on:
        return CurrentSubscription(PRO, renews_on=credit_ends_on)
    return CurrentSubscription(FREE)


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


def code_for(user: User) -> str:
    """The creator's referral code, like LYES-4F2K, made on first use."""
    existing = _code_of(user)
    if existing:
        return existing
    prefix = _code_prefix(user.name)
    for _ in range(_CODE_ATTEMPTS):
        suffix = "".join(secrets.choice(_CODE_ALPHABET) for _ in range(4))
        try:
            with transaction.atomic():
                return ReferralCode.objects.create(
                    user=user, code=f"{prefix}-{suffix}"
                ).code
        except IntegrityError:
            # The code is taken, or a parallel request just made this user's.
            existing = _code_of(user)
            if existing:
                return existing
    message = "No free referral code was found."
    raise RuntimeError(message)


def referral_of(user: User) -> ReferralSummary:
    """The code, and the creators who joined with it and verified their
    email: each earned the inviter one month."""
    credited = Referral.objects.filter(inviter=user, credited_at__isnull=False).count()
    return ReferralSummary(
        code_for(user), joined_count=credited, months_earned=credited
    )


def join_with_code(invitee: User, code: str) -> None:
    """Links a new creator to the owner of [code]. An unknown code, the
    creator's own, or a second code is ignored: it never blocks a sign-up."""
    owner = ReferralCode.objects.filter(code=code.strip().upper()).first()
    if owner is None or owner.user_id == invitee.pk:
        return
    Referral.objects.get_or_create(
        invitee=invitee, defaults={"inviter_id": owner.user_id}
    )


def credit_referral(invitee: User) -> None:
    """Gives the invitee and the inviter one month of Pro each, once, when
    the invitee's email is verified."""
    with transaction.atomic():
        referral = (
            Referral.objects.select_for_update()
            .filter(invitee=invitee, credited_at__isnull=True)
            .first()
        )
        if referral is None:
            return
        referral.credited_at = timezone.now()
        referral.save(update_fields=["credited_at", "updated_at"])
        _add_credit(invitee)
        if referral.inviter is not None:
            _add_credit(referral.inviter)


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


def _add_credit(user: User) -> None:
    """Extends any credit still running, from today otherwise. The row is
    locked: two invitees verifying at once each add their month."""
    subscription, _ = Subscription.objects.select_for_update().get_or_create(user=user)
    today = _today_of(user)
    start = max(today, subscription.credit_ends_on or today)
    subscription.credit_ends_on = start + REFERRAL_CREDIT
    subscription.save(update_fields=["credit_ends_on", "updated_at"])


def _code_of(user: User) -> str | None:
    return ReferralCode.objects.filter(user=user).values_list("code", flat=True).first()


def _code_prefix(name: str) -> str:
    """The name's first Latin letters, accents removed, or PUSH."""
    letters = [
        char
        for char in unicodedata.normalize("NFKD", name).upper()
        if "A" <= char <= "Z"
    ]
    if len(letters) < _PREFIX_MIN:
        return "PUSH"
    return "".join(letters[:_PREFIX_MAX])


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
