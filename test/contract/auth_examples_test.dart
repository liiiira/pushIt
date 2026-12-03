import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/user_json.dart';
import 'package:pushit/domain/domain.dart';

import 'contract_cases.dart';

/// The backend checks its responses against the same example files.
void main() {
  test('me.json decodes to a User', () {
    expect(
      userFromJson(contractExample('me.json')),
      const User(
        id: '3f6c2a54-8d1e-4f0a-9b6e-2c1d7e5a9f10',
        name: 'Lyes B.',
        email: 'lyes@example.com',
        isEmailVerified: true,
      ),
    );
  });

  test('auth_tokens.json decodes to tokens and a user', () {
    final json = contractExample('auth_tokens.json');

    expect(tokensFromJson(json).access, startsWith('eyJ'));
    expect(
      userFromJson(json['user']! as Map<String, Object?>).isEmailVerified,
      isFalse,
    );
  });

  test('auth_refresh.json decodes to tokens', () {
    expect(
      tokensFromJson(contractExample('auth_refresh.json')),
      isA<AuthTokens>().having((t) => t.refresh, 'refresh', startsWith('eyJ')),
    );
  });
}
