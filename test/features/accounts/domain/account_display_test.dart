import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/domain/account_display.dart';

ConnectedAccount _account(String type, {AccountHealth? health}) =>
    ConnectedAccount(
      id: type,
      platform: PlatformId.youtube,
      handle: '@lyesmakes',
      label: 'Lyes makes',
      accountType: type,
      mode: AccountMode.automatic,
      health: health ?? AccountHealth.connected,
    );

void main() {
  test('channels and pages go by their name, others by their handle', () {
    expect(accountDisplayName(_account('channel')), 'Lyes makes');
    expect(accountDisplayName(_account('page')), 'Lyes makes');
    expect(accountDisplayName(_account('creator')), '@lyesmakes');
    expect(accountDisplayName(_account('personal')), '@lyesmakes');
  });

  test('offers Reconnect before and after the sign-in runs out', () {
    expect(canReconnect(_account('channel')), isFalse);
    expect(
      canReconnect(_account('channel', health: AccountHealth.expiringSoon)),
      isTrue,
    );
    expect(
      canReconnect(_account('channel', health: AccountHealth.expired)),
      isTrue,
    );
  });

  test('counts the whole days left on the sign-in, rounding up', () {
    final now = DateTime(2026, 11, 12, 15, 48);
    ConnectedAccount expiring(DateTime? at) =>
        _account('creator').copyWith(signInExpiresAt: () => at);

    expect(signInDaysLeft(expiring(null), now: now), isNull);
    expect(
      signInDaysLeft(expiring(now.add(const Duration(days: 52))), now: now),
      52,
    );
    expect(
      signInDaysLeft(expiring(now.add(const Duration(hours: 1))), now: now),
      1,
    );
    expect(signInDaysLeft(expiring(now), now: now), 0);
    expect(
      signInDaysLeft(expiring(now.subtract(const Duration(days: 1))), now: now),
      0,
    );
  });
}
