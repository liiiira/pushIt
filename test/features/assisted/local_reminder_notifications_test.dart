import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/notifications/notification_taps.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

const _reminder = AssistedReminder(
  postId: 'post-behind-the-desk',
  platform: PlatformId.instagram,
  postTitle: 'Behind the desk',
);

const _notice = ReminderNotice(
  reminder: _reminder,
  title: 'Ready to post on Instagram',
  body: 'Tap to post Behind the desk on Instagram. Your caption is copied.',
  openLabel: 'Open Instagram',
  remindLabel: 'Remind me in 30 min',
  channelName: 'Assisted posting reminders',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls; // fresh for each test
  late Object? Function(MethodCall call) reply; // fresh for each test
  late List<ReminderResponse> responses; // fresh for each test
  late LocalReminderNotifications notifications; // fresh for each test

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    calls = [];
    reply = (_) => true;
    responses = [];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return reply(call);
    });
    notifications = LocalReminderNotifications();
  });

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  Future<void> respond({String? actionId, String? payload}) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(
        MethodCall('didReceiveNotificationResponse', {
          'notificationId': _reminder.notificationId,
          'actionId': actionId,
          'payload': payload ?? _reminder.payload,
          'notificationResponseType': actionId == null ? 0 : 1,
        }),
      ),
      (_) {},
    );
  }

  test('shows G1 with its two actions, both opening the app', () async {
    await notifications.show(_notice);

    final show = calls.singleWhere((call) => call.method == 'show');
    final arguments = show.arguments as Map<Object?, Object?>;
    expect(arguments['id'], _reminder.notificationId);
    expect(arguments['title'], 'Ready to post on Instagram');
    expect(arguments['body'], startsWith('Tap to post Behind the desk'));
    expect(arguments['payload'], _reminder.payload);
    final android = arguments['platformSpecifics']! as Map<Object?, Object?>;
    expect(android['channelName'], 'Assisted posting reminders');
    final actions = (android['actions']! as List<Object?>)
        .cast<Map<Object?, Object?>>();
    expect(
      [for (final a in actions) a['title']],
      ['Open Instagram', 'Remind me in 30 min'],
    );
    expect([for (final a in actions) a['showsUserInterface']], [true, true]);
  });

  test('a tap and each action come back as the right response', () async {
    await notifications.initialize(onResponse: responses.add);

    await respond();
    await respond(actionId: 'open');
    await respond(actionId: 'remind');
    await respond(payload: 'not a reminder');

    expect(responses, const [
      (
        postId: 'post-behind-the-desk',
        platform: PlatformId.instagram,
        action: ReminderAction.tap,
      ),
      (
        postId: 'post-behind-the-desk',
        platform: PlatformId.instagram,
        action: ReminderAction.open,
      ),
      (
        postId: 'post-behind-the-desk',
        platform: PlatformId.instagram,
        action: ReminderAction.remind,
      ),
    ]);
  });

  test('every tap also reaches NotificationTaps, pushes included', () async {
    final taps = <String?>[];
    final subscription = NotificationTaps.payloads.listen(taps.add);
    addTearDown(subscription.cancel);
    await notifications.initialize(onResponse: responses.add);

    await respond();
    await respond(payload: 'push:{"kind":"published"}');
    await Future<void>.delayed(Duration.zero);

    expect(taps, [_reminder.payload, 'push:{"kind":"published"}']);
    expect(responses, hasLength(1));
  });

  test('asks for the Android permission', () async {
    await notifications.requestPermission();

    expect(
      calls.map((call) => call.method),
      contains('requestNotificationsPermission'),
    );
  });

  test('cancels a reminder by its id', () async {
    await notifications.cancel(_reminder);

    final cancel = calls.singleWhere((call) => call.method == 'cancel');
    expect(
      (cancel.arguments as Map<Object?, Object?>)['id'],
      _reminder.notificationId,
    );
  });

  test('the response that launched the app, if any', () async {
    reply = (call) => call.method == 'getNotificationAppLaunchDetails'
        ? {
            'notificationLaunchedApp': true,
            'notificationResponse': {
              'notificationId': _reminder.notificationId,
              'actionId': 'open',
              'payload': _reminder.payload,
              'notificationResponseType': 1,
            },
          }
        : true;
    expect(await notifications.launchResponse(), (
      postId: 'post-behind-the-desk',
      platform: PlatformId.instagram,
      action: ReminderAction.open,
    ));

    reply = (call) => call.method == 'getNotificationAppLaunchDetails'
        ? {'notificationLaunchedApp': false}
        : true;
    expect(await notifications.launchResponse(), isNull);
  });

  test('a failing plugin never throws: reminders are best effort', () async {
    reply = (call) => throw PlatformException(code: 'denied');

    await expectLater(
      notifications.initialize(onResponse: responses.add),
      completes,
    );
    await expectLater(notifications.requestPermission(), completes);
    await expectLater(notifications.show(_notice), completes);
    await expectLater(notifications.cancel(_reminder), completes);
    expect(await notifications.launchResponse(), isNull);
  });
}
