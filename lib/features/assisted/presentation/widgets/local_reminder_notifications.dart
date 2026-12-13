import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/app_info.dart';
import 'package:pushit/core/notifications/notification_taps.dart';
import 'package:pushit/features/assisted/domain/assisted_reminders.dart';
import 'package:pushit/features/assisted/presentation/widgets/reminder_notifications.dart';

/// [ReminderNotifications] on the device, with flutter_local_notifications.
///
/// Both actions open the app (`showsUserInterface`): the fakes live in
/// memory, so a background isolate could not snooze the post.
///
/// Best effort: a plugin failure (no permission, no plugin) is ignored, and
/// Home and Activity still show the post waiting.
final class LocalReminderNotifications implements ReminderNotifications {
  new([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String _channelId = 'assisted-reminders';
  static const String _openAction = 'open';
  static const String _remindAction = 'remind';

  final FlutterLocalNotificationsPlugin _plugin;

  @override
  Future<void> initialize({
    required ValueChanged<ReminderResponse> onResponse,
  }) => _ignoringFailures(
    () => _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(notificationIcon),
      ),
      onDidReceiveNotificationResponse: (response) {
        // The app's one tap callback: push notifications hear theirs there.
        NotificationTaps.add(response.payload);
        if (_responseOf(response) case final reminder?) onResponse(reminder);
      },
    ),
  );

  @override
  Future<void> requestPermission() => _ignoringFailures(() async {
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  });

  @override
  Future<void> show(ReminderNotice notice) => _ignoringFailures(
    () => _plugin.show(
      id: notice.reminder.notificationId,
      title: notice.title,
      body: notice.body,
      payload: notice.reminder.payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          notice.channelName,
          importance: Importance.high,
          priority: Priority.high,
          actions: [
            AndroidNotificationAction(
              _openAction,
              notice.openLabel,
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              _remindAction,
              notice.remindLabel,
              showsUserInterface: true,
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Future<void> cancel(AssistedReminder reminder) =>
      _ignoringFailures(() => _plugin.cancel(id: reminder.notificationId));

  @override
  Future<void> cancelAll() => _ignoringFailures(_plugin.cancelAll);

  @override
  Future<ReminderResponse?> launchResponse() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details == null || !details.didNotificationLaunchApp) return null;
      return response == null ? null : _responseOf(response);
    } on Object {
      return null;
    }
  }

  static ReminderResponse? _responseOf(NotificationResponse response) {
    final target = reminderTargetOf(response.payload);
    if (target == null) return null;
    return (
      postId: target.postId,
      platform: target.platform,
      action: switch (response.actionId) {
        _openAction => ReminderAction.open,
        _remindAction => ReminderAction.remind,
        _ => ReminderAction.tap,
      },
    );
  }

  static Future<void> _ignoringFailures(Future<void> Function() run) async {
    try {
      await run();
    } on Object {
      // Best effort (see the class doc).
    }
  }
}
