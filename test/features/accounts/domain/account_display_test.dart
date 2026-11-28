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
}
