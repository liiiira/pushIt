import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/push/push_notifications.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('en'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the text a push shows', () {
    ({String title, String body}) text(PushMessage message) =>
        pushNotificationText(_l10n, message);

    test('published, with how many platforms', () {
      expect(
        text(
          const PushMessage(
            kind: ActivityKind.published,
            postTitle: 'Morning b-roll',
            platformCount: 3,
          ),
        ),
        (title: 'Morning b-roll published', body: 'Live on 3 platforms.'),
      );
    });

    test('failed, on which platform', () {
      expect(
        text(
          const PushMessage(
            kind: ActivityKind.failed,
            postTitle: 'Mic test',
            platform: PlatformId.tiktok,
          ),
        ),
        (
          title: 'Mic test failed on TikTok',
          body: 'Open it to see why, then retry.',
        ),
      );
    });

    test('an account to reconnect', () {
      expect(
        text(
          const PushMessage(
            kind: ActivityKind.reconnectNeeded,
            platform: PlatformId.youtube,
          ),
        ),
        (
          title: 'YouTube needs reconnecting',
          body: 'Reconnect it before your next post.',
        ),
      );
    });

    test('an assisted post confirmed', () {
      expect(
        text(
          const PushMessage(
            kind: ActivityKind.assistedConfirmed,
            postTitle: 'Behind the desk',
            platform: PlatformId.instagram,
          ),
        ),
        (title: 'Post Behind the desk on Instagram', body: 'Marked as posted.'),
      );
    });
  });

  group('showing a push in the background', () {
    late List<MethodCall> calls; // fresh for each test
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      calls = [];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return true;
      });
    });

    tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    Map<Object?, Object?> shown() =>
        calls.singleWhere((call) => call.method == 'show').arguments
            as Map<Object?, Object?>;

    test('a post update, with the push in its payload', () async {
      const data = {
        'kind': 'published',
        'post_id': 'p1',
        'post_title': 'Morning b-roll',
        'platform_count': '3',
      };

      await showPushNotification(
        FlutterLocalNotificationsPlugin(),
        _l10n,
        data,
      );

      final show = shown();
      expect(show['title'], 'Morning b-roll published');
      expect(show['body'], 'Live on 3 platforms.');
      expect(pushMessageFromPayload(show['payload'] as String?)?.postId, 'p1');
      final android = show['platformSpecifics']! as Map<Object?, Object?>;
      expect(android['channelName'], 'Post updates');
    });

    test('an assisted reminder is G1 itself, so a tap works as G1', () async {
      await showPushNotification(
        FlutterLocalNotificationsPlugin(),
        _l10n,
        const {
          'kind': 'assistedReminder',
          'post_id': 'post-behind-the-desk',
          'post_title': 'Behind the desk',
          'platform': 'instagram',
        },
      );

      const reminder = AssistedReminder(
        postId: 'post-behind-the-desk',
        platform: PlatformId.instagram,
        postTitle: 'Behind the desk',
      );
      final show = shown();
      expect(show['id'], reminder.notificationId);
      expect(show['payload'], reminder.payload);
      expect(show['title'], 'Ready to post on Instagram');
    });

    test('a push this version does not know shows nothing', () async {
      await showPushNotification(
        FlutterLocalNotificationsPlugin(),
        _l10n,
        const {'kind': 'somethingNew'},
      );

      expect(calls.where((call) => call.method == 'show'), isEmpty);
    });
  });

  test('without the Firebase values, push stays unavailable', () async {
    expect(firebaseOptionsOf(const {}), isNull);
    expect(await startFirebasePush(options: null), isA<PushUnavailable>());
  });

  test('the Firebase values from google-services.json make the options', () {
    final options = firebaseOptionsOf(const {
      'FIREBASE_API_KEY': 'key',
      'FIREBASE_APP_ID': '1:2:android:3',
      'FIREBASE_SENDER_ID': '2',
      'FIREBASE_PROJECT_ID': 'pushit-app',
    });

    expect(options?.projectId, 'pushit-app');
    expect(options?.messagingSenderId, '2');
  });
}
