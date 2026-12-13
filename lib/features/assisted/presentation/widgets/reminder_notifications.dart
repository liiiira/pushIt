import 'package:equatable/equatable.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/domain/assisted_reminders.dart';

/// What the creator did with a G1 notification.
enum ReminderAction {
  /// Tapped the notification itself.
  tap,

  /// "Open {platform}".
  open,

  /// "Remind me in 30 min".
  remind,
}

typedef ReminderResponse = ({
  String postId,
  PlatformId platform,
  ReminderAction action,
});

/// A G1 notification, with its texts already in the user's language.
final class ReminderNotice extends Equatable {
  const new({
    required this.reminder,
    required this.title,
    required this.body,
    required this.openLabel,
    required this.remindLabel,
    required this.channelName,
  });

  final AssistedReminder reminder;
  final String title;
  final String body;
  final String openLabel;
  final String remindLabel;

  /// The Android notification channel's name, shown in system settings.
  final String channelName;

  @override
  List<Object?> get props => [
    reminder,
    title,
    body,
    openLabel,
    remindLabel,
    channelName,
  ];
}

/// The device's notifications, behind an interface so tests use a fake.
abstract interface class ReminderNotifications {
  /// Sets up the plugin; [onResponse] receives taps and action buttons.
  Future<void> initialize({required ValueChanged<ReminderResponse> onResponse});

  /// Asks for the notification permission (Android 13 and later).
  Future<void> requestPermission();

  Future<void> show(ReminderNotice notice);

  /// Removes [reminder]'s notification, once it is handled in the app.
  Future<void> cancel(AssistedReminder reminder);

  /// Removes every notification the app shows, reminders and pushes alike:
  /// once signed out, nothing of the account stays in the tray.
  Future<void> cancelAll();

  /// The response that started the app: a tap after Android closed it,
  /// which never reaches `onResponse`.
  Future<ReminderResponse?> launchResponse();
}
