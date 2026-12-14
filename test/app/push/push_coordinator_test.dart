import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/app/push/push_coordinator.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/domain/domain.dart';

/// Firebase, scripted.
final class _Messages implements PushMessages {
  String? current = 'token-1';
  PushMessage? launch;
  final changes = StreamController<String>.broadcast();
  final pushes = StreamController<PushMessage>.broadcast();
  final taps = StreamController<PushMessage>.broadcast();

  @override
  Future<String?> token() async => current;

  @override
  Stream<String> get tokenChanges => changes.stream;

  @override
  Stream<PushMessage> get received => pushes.stream;

  @override
  Stream<PushMessage> get opened => taps.stream;

  @override
  Future<PushMessage?> launchMessage() async => launch;
}

final class _Tokens implements PushTokenRepository {
  final List<String> registered = [];
  AppFailure? fails;

  @override
  Future<void> register(String token) async {
    if (fails case final failure?) throw failure;
    registered.add(token);
  }
}

const _sara = User(
  id: 'u1',
  name: 'Sara',
  email: 'sara@example.com',
  isEmailVerified: true,
);

void main() {
  late _Messages messages;
  late _Tokens tokens;
  late StreamController<User?> users;
  late RefreshBus bus;
  late List<String> opened;
  late PushCoordinator coordinator;

  setUp(() {
    messages = _Messages();
    tokens = _Tokens();
    users = StreamController.broadcast();
    bus = RefreshBus();
    opened = [];
    coordinator = PushCoordinator(
      messages: messages,
      tokens: tokens,
      users: users.stream,
      refreshBus: bus,
      open: opened.add,
    );
  });

  tearDown(() async {
    coordinator.dispose();
    await users.close();
    await bus.dispose();
  });

  test('registers the device each time a creator signs in', () async {
    coordinator.start();
    users.add(null);
    await pumpEventQueue();
    expect(tokens.registered, isEmpty);

    users.add(_sara);
    await pumpEventQueue();

    expect(tokens.registered, ['token-1']);
  });

  test('registers a new token while signed in, not while signed out', () async {
    coordinator.start();
    users.add(_sara);
    await pumpEventQueue();

    messages.changes.add('token-2');
    await pumpEventQueue();
    users.add(null);
    await pumpEventQueue();
    messages.changes.add('token-3');
    await pumpEventQueue();

    expect(tokens.registered, ['token-1', 'token-2']);
  });

  test('without push, nothing is registered', () async {
    messages.current = null;
    coordinator.start();

    users.add(_sara);
    await pumpEventQueue();

    expect(tokens.registered, isEmpty);
  });

  test('a failed registration is tried again at the next sign-in', () async {
    tokens.fails = const NetworkFailure();
    coordinator.start();
    users.add(_sara);
    await pumpEventQueue();

    tokens.fails = null;
    users
      ..add(null)
      ..add(_sara);
    await pumpEventQueue();

    expect(tokens.registered, ['token-1']);
  });

  test('any push refreshes the remote data', () async {
    final reasons = <RefreshReason>[];
    final listening = bus.signals.listen(reasons.add);
    addTearDown(listening.cancel);
    coordinator.start();

    messages.pushes.add(const PushMessage(kind: ActivityKind.published));
    await pumpEventQueue();

    expect(reasons, [RefreshReason.pushed]);
  });

  test(
    'a tap opens the push, and so does the one that launched the app',
    () async {
      messages.launch = const PushMessage(
        kind: ActivityKind.reconnectNeeded,
        platform: PlatformId.youtube,
      );
      coordinator.start();
      await pumpEventQueue();

      messages.taps.add(
        const PushMessage(kind: ActivityKind.failed, postId: 'p1'),
      );
      await pumpEventQueue();

      expect(opened, [RoutePaths.accounts, RoutePaths.libraryPostFor('p1')]);
    },
  );

  group('routeFor (docs/API.md §4.4, Push)', () {
    for (final (message, route) in [
      (
        const PushMessage(kind: ActivityKind.published, postId: 'p1'),
        RoutePaths.libraryPostFor('p1'),
      ),
      (
        const PushMessage(kind: ActivityKind.failed, postId: 'p1'),
        RoutePaths.libraryPostFor('p1'),
      ),
      (
        const PushMessage(kind: ActivityKind.assistedConfirmed, postId: 'p1'),
        RoutePaths.libraryPostFor('p1'),
      ),
      (
        const PushMessage(
          kind: ActivityKind.reconnectNeeded,
          platform: PlatformId.tiktok,
        ),
        RoutePaths.accounts,
      ),
      (
        const PushMessage(
          kind: ActivityKind.assistedReminder,
          postId: 'p1',
          platform: PlatformId.instagram,
        ),
        // From a reminder: once posted, G2 shows the post.
        RoutePaths.assistedFor('p1', 'instagram', fromReminder: true),
      ),
      // Without what the screen needs: the activity list.
      (const PushMessage(kind: ActivityKind.published), RoutePaths.activity),
      (
        const PushMessage(kind: ActivityKind.assistedReminder, postId: 'p1'),
        RoutePaths.activity,
      ),
    ]) {
      test('${message.kind.name} opens $route', () {
        expect(routeFor(message), route);
      });
    }
  });
}
