import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/billing_json.dart';
import 'package:pushit/domain/domain.dart';

import 'contract_cases.dart';

/// The backend checks its responses against the same example files.
void main() {
  test('billing_subscription.json decodes to a paid plan', () {
    final subscription = subscriptionFromJson(
      contractExample('billing_subscription.json'),
    );

    expect(subscription.plan, planFor(PlanTier.pro));
    expect(subscription.period, BillingPeriod.monthly);
    expect(subscription.renewsOn, DateTime(2026, 12, 12));
  });

  test('Free has no period and no renewal', () {
    final subscription = subscriptionFromJson({
      ...contractExample('billing_subscription.json'),
      'plan': caseList(contractCases('plans.json'), 'plans').first,
      'period': null,
      'renews_on': null,
    });

    expect(subscription, const Subscription(plan: freePlan));
  });

  test('every plan of plans.json decodes to the app catalogue', () {
    expect([
      for (final json in caseList(contractCases('plans.json'), 'plans'))
        planFromJson(json),
    ], allPlans);
  });

  test('billing_usage.json decodes to usage', () {
    expect(
      usageFromJson(contractExample('billing_usage.json')),
      Usage(
        postsThisMonth: 4,
        connectedAccounts: 2,
        resetsOn: DateTime(2026, 12),
      ),
    );
  });

  test('billing_referral.json decodes to a referral', () {
    expect(
      referralFromJson(contractExample('billing_referral.json')),
      const Referral(code: 'LYES-4F2K', joinedCount: 2, monthsEarned: 2),
    );
  });

  test('each paid plan and period has the product id of products.json', () {
    final products = caseList(contractCases('products.json'), 'products');

    expect(products, hasLength(4));
    for (final product in products) {
      final tier = PlanTier.values.byName(product['tier']! as String);
      final period = BillingPeriod.values.byName(product['period']! as String);
      expect(productIdFor(tier, period), product['product_id']);
    }
  });
}
