import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:pushit/core/app_info.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/notifications/notification_taps.dart';
import 'package:pushit/data/remote/firebase_push_messages.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';

/// Firebase, from the values of the Android app's `google-services.json`
/// passed as dart-defines (`tool/firebase_defines.sh`): no Gradle plugin, and
/// a build without them simply has no push.
FirebaseOptions? firebaseOptions() => firebaseOptionsOf(const {
  'FIREBASE_API_KEY': String.fromEnvironment('FIREBASE_API_KEY'),
  'FIREBASE_APP_ID': String.fromEnvironment('FIREBASE_APP_ID'),
  'FIREBASE_SENDER_ID': String.fromEnvironment('FIREBASE_SENDER_ID'),
  'FIREBASE_PROJECT_ID': String.fromEnvironment('FIREBASE_PROJECT_ID'),
});

/// The options from [values]; `null` unless every value is set.
FirebaseOptions? firebaseOptionsOf(Map<String, String> values) {
  String? value(String name) {
    final text = values[name];
    return text == null || text.isEmpty ? null : text;
  }

  final apiKey = value('FIREBASE_API_KEY');
  final appId = value('FIREBASE_APP_ID');
  final senderId = value('FIREBASE_SENDER_ID');
  final projectId = value('FIREBASE_PROJECT_ID');
  if (apiKey == null ||
      appId == null ||
      senderId == null ||
      projectId == null) {
    return null;
  }
  return FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: senderId,
    projectId: projectId,
  );
}

/// Push on Firebase, or [PushUnavailable] without [options] or when
/// Firebase cannot start: everything else about push works without it.
Future<PushMessages> startFirebasePush({
  required FirebaseOptions? options,
}) async {
  if (options == null) return const PushUnavailable();
  try {
    await Firebase.initializeApp(options: options);
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundMessage);
    return FirebasePushMessages(
      messaging: FirebaseMessaging.instance,
      foreground: FirebaseMessaging.onMessage,
      taps: NotificationTaps.payloads,
      launchPayload: _launchPayload,
    );
  } on Object {
    return const PushUnavailable();
  }
}

Future<String?> _launchPayload() async {
  try {
    final details = await FlutterLocalNotificationsPlugin()
        .getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return details.notificationResponse?.payload;
  } on Object {
    return null;
  }
}

/// A push that arrives while the app is in the background or closed: its
/// own isolate, so it starts Firebase and the plugins itself, and writes the
/// text in the device's language.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundMessage(RemoteMessage message) async {
  DartPluginRegistrant.ensureInitialized();
  final options = firebaseOptions();
  if (options == null) return;
  await Firebase.initializeApp(options: options);
  await showPushNotification(
    FlutterLocalNotificationsPlugin(),
    lookupAppLocalizations(_deviceLocale()),
    message.data,
  );
}

Locale _deviceLocale() {
  final device = PlatformDispatcher.instance.locale;
  const supported = AppLocalizations.supportedLocales;
  return supported.firstWhere(
    (locale) => locale.languageCode == device.languageCode,
    orElse: () => supported.first,
  );
}

const String _channelId = 'post-updates';

/// Shows the push [data] as a notification (docs/API.md §4.4, Push).
///
/// An assisted reminder is G1 itself, with G1's id and payload, so a tap or
/// an action does what G1's does and a later G1 replaces it. The others
/// carry the push in their payload, for `FirebasePushMessages.opened`.
Future<void> showPushNotification(
  FlutterLocalNotificationsPlugin plugin,
  AppLocalizations l10n,
  Map<String, Object?> data,
) async {
  final message = pushMessageFromData(data);
  if (message == null) return;
  await plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings(notificationIcon),
    ),
  );
  final postId = message.postId;
  final platform = message.platform;
  if (message.kind == ActivityKind.assistedReminder &&
      postId != null &&
      platform != null) {
    final reminder = AssistedReminder(
      postId: postId,
      platform: platform,
      postTitle: message.postTitle ?? '',
    );
    final name = l10n.platformName(platform);
    await LocalReminderNotifications(plugin).show(
      ReminderNotice(
        reminder: reminder,
        title: l10n.assistedReminderTitle(name),
        body: l10n.assistedReminderBody(name, reminder.postTitle),
        openLabel: l10n.assistedOpen(name),
        remindLabel: l10n.assistedRemind,
        channelName: l10n.assistedReminderChannel,
      ),
    );
    return;
  }
  final text = pushNotificationText(l10n, message);
  final payload = pushPayloadOf({
    for (final MapEntry(:key, :value) in data.entries)
      if (value is String) key: value,
  });
  await plugin.show(
    id: _idOf(payload),
    title: text.title,
    body: text.body,
    payload: payload,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        l10n.pushChannel,
        importance: Importance.high,
        priority: Priority.high,
      ),
    ),
  );
}

/// The notification's title and body for [message], in the app's words.
({String title, String body}) pushNotificationText(
  AppLocalizations l10n,
  PushMessage message,
) {
  final title = message.postTitle ?? '';
  final platform = switch (message.platform) {
    final platform? => l10n.platformName(platform),
    null => '',
  };
  return switch (message.kind) {
    ActivityKind.published => (
      title: l10n.activityPublishedTitle(title),
      body: l10n.pushPublishedBody(message.platformCount ?? 1),
    ),
    ActivityKind.failed => (
      title: l10n.activityFailedTitle(title, platform),
      body: l10n.pushFailedBody,
    ),
    ActivityKind.reconnectNeeded => (
      title: l10n.activityReconnectTitle(platform),
      body: l10n.pushReconnectBody,
    ),
    ActivityKind.assistedReminder => (
      title: l10n.assistedReminderTitle(platform),
      body: l10n.assistedReminderBody(platform, title),
    ),
    ActivityKind.assistedConfirmed => (
      title: l10n.activityAssistedTitle(title, platform),
      body: l10n.pushAssistedConfirmedBody,
    ),
  };
}

/// The same push always gets the same notification id (FNV-1a, 31 bits).
int _idOf(String payload) {
  var hash = 0x811c9dc5;
  for (final unit in payload.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}
