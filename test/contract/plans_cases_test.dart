import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

import 'contract_cases.dart';

void main() {
  final cases = contractCases('plans.json');

  Plan planNamed(Object? tier) =>
      planFor(PlanTier.values.asNameMap()[tier! as String]!);

  group('plans.json', () {
    test('the catalogue matches, plan by plan', () {
      final expected = caseList(cases, 'plans');

      expect(allPlans.map((p) => p.tier.name), [
        for (final c in expected) c['tier'],
      ]);
      for (final c in expected) {
        final plan = planNamed(c['tier']);
        expect(
          {
            'tier': plan.tier.name,
            'monthly_price_usd': plan.monthlyPriceUsd,
            'yearly_price_usd': plan.yearlyPriceUsd,
            'account_limit': plan.accountLimit,
            'monthly_post_limit': plan.monthlyPostLimit,
            'has_statistics': plan.hasStatistics,
            'has_x': plan.hasX,
            'has_caption_variants': plan.hasCaptionVariants,
          },
          c,
          reason: '${c['tier']}',
        );
      }
    });

    test('account limit', () {
      for (final c in caseList(cases, 'account_limit_reached')) {
        expect(
          isAccountLimitReached(
            planNamed(c['tier']),
            connectedAccounts: c['connected_accounts']! as int,
          ),
          c['reached'],
          reason: '$c',
        );
      }
    });

    test('post limit', () {
      for (final c in caseList(cases, 'post_limit_reached')) {
        expect(
          isPostLimitReached(
            planNamed(c['tier']),
            postsThisMonth: c['posts_this_month']! as int,
          ),
          c['reached'],
          reason: '$c',
        );
      }
    });
  });
}
