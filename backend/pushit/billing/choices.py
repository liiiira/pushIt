"""Choices of the billing app. Values are the app's Dart enum names (API.md §1)."""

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
