import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/account_json.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

import 'contract_cases.dart';

/// The backend checks its responses against the same example files.
void main() {
  test('accounts_list.json decodes to accounts', () {
    final json = contractExampleList('accounts_list.json');

    final account = accountFromJson(json.single);

    expect(account.platform, PlatformId.youtube);
    expect(account.mode, AccountMode.automatic);
    expect(account.health, AccountHealth.expiringSoon);
    expect(account.signInExpiresAt, DateTime.utc(2026, 12, 8, 10).toLocal());
  });

  test('an assisted account has no handle and no expiry', () {
    final account = accountFromJson(
      contractExample('accounts_connect_assisted.json'),
    );

    expect(account.mode, AccountMode.assisted);
    expect(account.handle, isEmpty);
    expect(account.signInExpiresAt, isNull);
  });

  test('accounts_oauth_complete.json decodes to an account', () {
    expect(
      accountFromJson(contractExample('accounts_oauth_complete.json')).id,
      isNotEmpty,
    );
  });

  test('accounts_connect.json carries the consent page', () {
    expect(
      contractExample('accounts_connect.json').string('authorization_url'),
      startsWith('https://'),
    );
  });

  test('accounts_tiktok.json decodes to what TikTok allows', () {
    expect(
      tiktokCreatorFromJson(contractExample('accounts_tiktok.json')),
      const TikTokCreator(
        username: 'lyes.makes',
        nickname: 'Lyes makes',
        privacyOptions: [TikTokPrivacy.followers, TikTokPrivacy.onlyMe],
        stitchOff: true,
        maxDuration: Duration(minutes: 10),
      ),
    );
  });
}
