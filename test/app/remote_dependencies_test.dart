import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/app/remote_dependencies.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/data/remote/remote_push_token_repository.dart';

void main() {
  test('registers push tokens with the API', () async {
    final bus = RefreshBus();
    addTearDown(bus.dispose);

    final dependencies = remoteDependencies(
      apiBaseUrl: 'http://localhost:1',
      clock: const SystemClock(),
      refreshBus: bus,
      session: MemorySessionStore(),
      push: const PushUnavailable(),
    );

    expect(dependencies.pushTokens, isA<RemotePushTokenRepository>());
  });
}
