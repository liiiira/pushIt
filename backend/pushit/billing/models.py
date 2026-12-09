from typing import ClassVar

from django.conf import settings
from django.db import models

from pushit.billing.choices import BillingPeriod, PlanTier
from pushit.core.models import BaseModel


class Subscription(BaseModel):
    """The creator's plan. No row means Free."""

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="subscription"
    )
    tier = models.CharField(
        max_length=16, choices=PlanTier.choices, default=PlanTier.FREE
    )
    # Empty on Free; the API sends null (docs/API.md §4.3).
    period = models.CharField(
        max_length=16, choices=BillingPeriod.choices, blank=True, default=""
    )
    renews_on = models.DateField(null=True, blank=True)
    # Referral credit: Pro until this day, in the creator's time zone, unless
    # a paid plan is in force (docs/API.md §4.3). Purchases never change it.
    credit_ends_on = models.DateField(null=True, blank=True)

    def __str__(self) -> str:
        return f"{self.user_id}:{self.tier}"


class MonthlyUsage(BaseModel):
    """Videos scheduled in one month of the user's own time zone.

    Billing's own counter: posts consume and release it, billing never counts
    posts (docs/BACKEND.md §4).
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="usage"
    )
    month = models.DateField(help_text="The first day of the month.")
    posts = models.PositiveIntegerField(default=0)

    class Meta:
        constraints: ClassVar[list] = [
            models.UniqueConstraint(
                fields=("user", "month"), name="billing_usage_one_per_month"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.user_id}:{self.month:%Y-%m}={self.posts}"


class Purchase(BaseModel):
    """A Google Play purchase. Its token belongs to one creator only: anyone
    who sees a token must not get the plan with it."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="purchases"
    )
    product_id = models.CharField(max_length=64)
    purchase_token = models.CharField(max_length=512, unique=True)
    expires_at = models.DateTimeField()

    def __str__(self) -> str:
        return f"{self.user_id}:{self.product_id}"


class ReferralCode(BaseModel):
    """The code a creator shares, made the first time they look at it."""

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="referral_code"
    )
    code = models.CharField(max_length=16, unique=True)

    def __str__(self) -> str:
        return self.code


class Referral(BaseModel):
    """A creator who joined with someone's code: one inviter, set once."""

    invitee = models.OneToOneField(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="referred_by"
    )
    # Null once the inviter deletes their account; the invitee keeps their month.
    inviter = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        related_name="referrals",
    )
    # Set when the invitee verified their email and both months were given.
    credited_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f"{self.inviter_id}->{self.invitee_id}"
