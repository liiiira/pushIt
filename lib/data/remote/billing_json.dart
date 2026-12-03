import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// `docs/api/cases/plans.json`, one plan.
Plan planFromJson(JsonMap json) => Plan(
  tier: json.named('tier', PlanTier.values),
  monthlyPriceUsd: json.integer('monthly_price_usd'),
  yearlyPriceUsd: json.integer('yearly_price_usd'),
  accountLimit: json.integer('account_limit'),
  monthlyPostLimit: json.integerOrNull('monthly_post_limit'),
  hasStatistics: json.boolean('has_statistics'),
  hasX: json.boolean('has_x'),
  hasCaptionVariants: json.boolean('has_caption_variants'),
);

/// `docs/api/examples/billing_subscription.json`. On Free, and during a
/// referral credit, there is no period.
Subscription subscriptionFromJson(JsonMap json) {
  final period = json.stringOrNull('period');
  return Subscription(
    plan: planFromJson(json.object('plan')),
    period: period == null ? null : BillingPeriod.values.byName(period),
    renewsOn: json.dateOrNull('renews_on'),
  );
}

/// `docs/api/examples/billing_usage.json`.
Usage usageFromJson(JsonMap json) => Usage(
  postsThisMonth: json.integer('posts_this_month'),
  connectedAccounts: json.integer('connected_accounts'),
  resetsOn: json.date('resets_on'),
);

/// `docs/api/examples/billing_referral.json`.
Referral referralFromJson(JsonMap json) => Referral(
  code: json.string('code'),
  joinedCount: json.integer('joined_count'),
  monthsEarned: json.integer('months_earned'),
);

/// The Google Play product that buys [tier] for [period]
/// (`docs/api/cases/products.json`). Free is not sold.
String productIdFor(PlanTier tier, BillingPeriod period) {
  assert(tier != PlanTier.free, 'Free is not a product');
  return 'pushit_${tier.name}_${period.name}';
}
