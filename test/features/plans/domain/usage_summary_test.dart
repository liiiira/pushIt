import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/plans.dart';

Usage _usage(int posts, int accounts) => Usage(
  postsThisMonth: posts,
  connectedAccounts: accounts,
  resetsOn: DateTime(2026, 12),
);

void main() {
  test('Free: videos against the monthly limit', () {
    final summary = UsageSummary.of(freePlan, _usage(7, 3));

    expect(summary.videosUsed, 7);
    expect(summary.videoLimit, 10);
    expect(summary.accountsUsed, 3);
    expect(summary.accountLimit, 3);
    expect(summary.progress, 0.7);
    expect(summary.isVideoLimitReached, isFalse);
    expect(summary.isAccountLimitReached, isTrue);
  });

  test('Pro: no video limit, so the bar follows the accounts', () {
    final summary = UsageSummary.of(proPlan, _usage(25, 4));

    expect(summary.videoLimit, isNull);
    expect(summary.progress, 0.4);
    expect(summary.isVideoLimitReached, isFalse);
  });

  test('never fills past the end', () {
    final summary = UsageSummary.of(freePlan, _usage(12, 3));

    expect(summary.progress, 1);
    expect(summary.isVideoLimitReached, isTrue);
  });
}
