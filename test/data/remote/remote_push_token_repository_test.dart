import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_push_token_repository.dart';

import 'http/fake_server.dart';

void main() {
  test('register sends this device token to the server', () async {
    final server = FakeServer(
      (request) =>
          request.uri.path == '/api/v1/devices' ? (204, null) : (404, null),
    );
    final session = MemorySessionStore();
    await session.writeTokens(const AuthTokens(access: 'a', refresh: 'r'));
    final api = ApiClient(
      baseUrl: 'http://api',
      session: session,
      adapter: server,
    );
    addTearDown(api.close);

    await RemotePushTokenRepository(api).register('phone-token');

    expect(FakeServer.bodyOf(server.to('devices').single), {
      'fcm_token': 'phone-token',
    });
  });
}
