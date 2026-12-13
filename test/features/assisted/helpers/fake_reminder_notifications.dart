import 'package:material_ui/material_ui.dart';
import 'package:pushit/features/assisted/assisted.dart';

/// Records what G1 shows and lets a test answer like the device.
final class FakeReminderNotifications implements ReminderNotifications {
  ValueChanged<ReminderResponse>? onResponse;
  final List<ReminderNotice> shown = [];
  final List<int> cancelled = [];
  int allCancelled = 0;
  int permissionRequests = 0;
  ReminderResponse? launch;

  @override
  Future<void> initialize({
    required ValueChanged<ReminderResponse> onResponse,
  }) async => this.onResponse = onResponse;

  @override
  Future<void> requestPermission() async => permissionRequests++;

  @override
  Future<void> show(ReminderNotice notice) async => shown.add(notice);

  @override
  Future<void> cancel(AssistedReminder reminder) async =>
      cancelled.add(reminder.notificationId);

  @override
  Future<void> cancelAll() async => allCancelled++;

  @override
  Future<ReminderResponse?> launchResponse() async => launch;
}
