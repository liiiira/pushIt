from rest_framework import serializers

from pushit.billing.choices import BillingPeriod, PlanTier


class PlanSerializer(serializers.Serializer):
    """docs/api/cases/plans.json, one plan."""

    tier = serializers.ChoiceField(choices=PlanTier.choices)
    monthly_price_usd = serializers.IntegerField()
    yearly_price_usd = serializers.IntegerField()
    account_limit = serializers.IntegerField()
    monthly_post_limit = serializers.IntegerField(allow_null=True)
    has_statistics = serializers.BooleanField()
    has_x = serializers.BooleanField()
    has_caption_variants = serializers.BooleanField()


class SubscriptionSerializer(serializers.Serializer):
    """docs/api/examples/billing_subscription.json."""

    plan = PlanSerializer()
    period = serializers.ChoiceField(choices=BillingPeriod.choices, allow_null=True)
    renews_on = serializers.DateField(allow_null=True)


class UsageSerializer(serializers.Serializer):
    """docs/api/examples/billing_usage.json."""

    posts_this_month = serializers.IntegerField()
    connected_accounts = serializers.IntegerField()
    resets_on = serializers.DateField()


class PurchaseSerializer(serializers.Serializer):
    product_id = serializers.CharField(max_length=64)
    purchase_token = serializers.CharField(max_length=512)


class ReferralSerializer(serializers.Serializer):
    """docs/api/examples/billing_referral.json."""

    code = serializers.CharField()
    joined_count = serializers.IntegerField()
    months_earned = serializers.IntegerField()
