import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_referral_repository.dart';
import 'package:pushit/domain/domain.dart';

import 'http/fake_server.dart';

void main() {
  test('referral reads the code and what it earned', () async {
    final server = FakeServer(
      (request) => request.uri.path == '/api/v1/referral'
          ? (200, {'code': 'LYES-4F2K', 'joined_count': 1, 'months_earned': 1})
          : (404, null),
    );
    final session = MemorySessionStore();
    await session.writeTokens(const AuthTokens(access: 'a', refresh: 'r'));
    final api = ApiClient(
      baseUrl: 'http://api',
      session: session,
      adapter: server,
    );
    addTearDown(api.close);

    expect(
      await RemoteReferralRepository(api).referral(),
      const Referral(code: 'LYES-4F2K', joinedCount: 1, monthsEarned: 1),
    );
  });
}
