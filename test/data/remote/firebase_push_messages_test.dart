// The fake stubs FirebaseMessaging's token calls, deprecated in favour of
// installation ids the server does not use (see FirebasePushMessages).
// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/data/remote/firebase_push_messages.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/domain/domain.dart';

class _MockMessaging extends Mock implements FirebaseMessaging;

class _MockSettings extends Mock implements NotificationSettings;

const _published = {
  'kind': 'published',
  'post_id': 'p1',
  'platform_count': '3',
};

void main() {
  late _MockMessaging messaging; // fresh for each test
  late StreamController<RemoteMessage> foreground; // fresh for each test
  late StreamController<String?> taps; // fresh for each test

  setUp(() {
    messaging = _MockMessaging();
    foreground = StreamController.broadcast();
    taps = StreamController.broadcast();
    when(() => messaging.requestPermission())
        .thenAnswer((_) async => _MockSettings());
    when(() => messaging.getToken()).thenAnswer((_) async => 'fcm-token');
    when(() => messaging.onTokenRefresh)
        .thenAnswer((_) => Stream.value('new-token'));
  });

  tearDown(() async {
    await foreground.close();
    await taps.close();
  });

  FirebasePushMessages push({String? launchPayload}) => FirebasePushMessages(
    messaging: messaging,
    foreground: foreground.stream,
    taps: taps.stream,
    launchPayload: () async => launchPayload,
  );

  test('asks for the notification permission, then gives the token', () async {
    expect(await push().token(), 'fcm-token');

    verifyInOrder([
      () => messaging.requestPermission(),
      () => messaging.getToken(),
    ]);
  });

  test('no token while FCM cannot give one', () async {
    when(() => messaging.getToken()).thenThrow(Exception('no network'));

    expect(await push().token(), isNull);
  });

  test("a new token comes from FCM's refreshes", () async {
    expect(await push().tokenChanges.first, 'new-token');
  });

  test('a push while the app runs is the activity item it announces', () async {
    final received = push().received.first;

    foreground
      ..add(const RemoteMessage(data: {'kind': 'unknownKind'}))
      ..add(const RemoteMessage(data: _published));

    expect(
      await received,
      const PushMessage(
        kind: ActivityKind.published,
        postId: 'p1',
        platformCount: 3,
      ),
    );
  });

  test(
    'a tap on a push notification opens it; a G1 tap is not a push',
    () async {
      final opened = push().opened.first;

      taps
        ..add('post-1|tiktok')
        ..add(pushPayloadOf(_published));

      expect((await opened).postId, 'p1');
    },
  );

  test('the push whose notification started the app', () async {
    final launch = push(launchPayload: pushPayloadOf(_published));

    expect((await launch.launchMessage())?.kind, ActivityKind.published);
    expect(await push(launchPayload: 'p|tiktok').launchMessage(), isNull);
  });
}
