import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/app_info.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_activity_repository.dart';
import 'package:pushit/data/remote/remote_feedback_repository.dart';
import 'package:pushit/data/remote/remote_notification_settings_repository.dart';
import 'package:pushit/domain/domain.dart';

import '../local/memory_value_caches.dart';
import 'http/fake_server.dart';

const Map<String, Object?> _item = {
  'id': 'i1',
  'kind': 'failed',
  'occurred_at': '2026-12-03T09:00:00Z',
  'post_id': 'p1',
  'post_title': 'Morning',
  'platform': 'tiktok',
  'platform_count': null,
};

const _lyes = User(
  id: 'u1',
  name: 'Lyes',
  email: 'l@x.io',
  isEmailVerified: true,
);

void main() {
  late Map<String, FakeReply> replies; // by "METHOD path"
  late FakeServer server;
  late ApiClient api;

  setUp(() async {
    replies = {};
    server = FakeServer((request) {
      final path = request.uri.path.replaceFirst('/api/v1/', '');
      return replies['${request.method} $path'] ?? (404, null);
    });
    final session = MemorySessionStore();
    await session.writeTokens(const AuthTokens(access: 'a', refresh: 'r'));
    api = ApiClient(baseUrl: 'http://api', session: session, adapter: server);
  });

  tearDown(() => api.close());

  test(
    'watchActivity reads the last 30 days and refreshes on a signal',
    () async {
      final bus = RefreshBus();
      final users = StreamController<User?>.broadcast();
      addTearDown(bus.dispose);
      addTearDown(users.close);
      replies['GET activity'] = (200, <Object?>[]);
      final repository = RemoteActivityRepository(
        api: api,
        refreshBus: bus,
        users: users.stream,
      );
      final watched = repository.watchActivity().take(2).toList();
      await pumpEventQueue();

      replies['GET activity'] = (200, [_item]);
      bus.signal(RefreshReason.pushed);

      final [before, after] = await watched;
      expect(before, isEmpty);
      expect(after.single.kind, ActivityKind.failed);
      expect(after.single.platform, PlatformId.tiktok);
    },
  );

  test('a start without network shows the activity kept (I1)', () async {
    final bus = RefreshBus();
    final users = StreamController<User?>.broadcast();
    addTearDown(bus.dispose);
    addTearDown(users.close);
    final caches = MemoryValueCaches();
    RemoteActivityRepository start() => RemoteActivityRepository(
      api: api,
      refreshBus: bus,
      users: users.stream,
      keep: caches.named,
    );
    replies['GET activity'] = (200, [_item]);
    final online = start();
    users.add(_lyes);
    await pumpEventQueue();
    await online.watchActivity().first;
    await pumpEventQueue();

    server.handle = (request) => throw noConnection(request);
    final restarted = start();
    users.add(_lyes);
    await pumpEventQueue();

    final items = await restarted.watchActivity().first;
    expect(items.single.kind, ActivityKind.failed);
  });

  group('notification settings', () {
    const chosen = NotificationPreferences(
      published: false,
      failed: true,
      reconnectReminders: true,
      assisted: false,
      weeklyPlan: true,
    );

    test('load reads the preferences', () async {
      replies['GET settings/notifications'] = (
        200,
        {
          'published': false,
          'failed': true,
          'reconnect_reminders': true,
          'assisted': false,
          'weekly_plan': true,
        },
      );

      expect(await RemoteNotificationSettingsRepository(api).load(), chosen);
    });

    test('save sends all five', () async {
      replies['PUT settings/notifications'] = (200, <String, Object?>{});

      await RemoteNotificationSettingsRepository(api).save(chosen);

      expect(FakeServer.bodyOf(server.to('settings/notifications').single), {
        'published': false,
        'failed': true,
        'reconnect_reminders': true,
        'assisted': false,
        'weekly_plan': true,
      });
    });
  });

  group('feedback', () {
    setUp(() => replies['POST feedback'] = (204, null));

    test('sends the device details only when the creator allows it', () async {
      final repository = RemoteFeedbackRepository(
        api,
        deviceDetails: () => 'pushIt 0.1.0 · android 14 · fr_DZ',
      );

      await repository.send(
        FeedbackKind.problem,
        'Slow calendar',
        includeDeviceDetails: true,
      );
      await repository.send(
        FeedbackKind.idea,
        'Dark calendar',
        includeDeviceDetails: false,
      );

      expect(server.to('feedback').map(FakeServer.bodyOf), [
        {
          'kind': 'problem',
          'message': 'Slow calendar',
          'device_details': 'pushIt 0.1.0 · android 14 · fr_DZ',
        },
        {'kind': 'idea', 'message': 'Dark calendar', 'device_details': null},
      ]);
    });

    test('a refused message fails the send', () async {
      replies['POST feedback'] = (
        429,
        {
          'error': {'code': 'throttled', 'message': 'Request was throttled.'},
        },
      );

      await expectLater(
        RemoteFeedbackRepository(api)
            .send(FeedbackKind.other, 'Hi', includeDeviceDetails: false),
        throwsA(isA<AppFailure>()),
      );
    });

    test('the device line names the app and the system, nothing else', () {
      final line = deviceDetailsLine();

      expect(line, startsWith('pushIt $appVersion · '));
      expect(line.split(' · '), hasLength(2));
      expect(line.length, lessThanOrEqualTo(500));
    });
  });
}
