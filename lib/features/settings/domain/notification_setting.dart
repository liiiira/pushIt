import 'package:pushit/domain/domain.dart';

/// The five switches of H4, in their order.
enum NotificationSetting {
  published,
  failed,
  reconnectReminders,
  assisted,
  weeklyPlan,
}

extension NotificationSettingValues on NotificationPreferences {
  bool valueOf(NotificationSetting setting) => switch (setting) {
    NotificationSetting.published => published,
    NotificationSetting.failed => failed,
    NotificationSetting.reconnectReminders => reconnectReminders,
    NotificationSetting.assisted => assisted,
    NotificationSetting.weeklyPlan => weeklyPlan,
  };

  NotificationPreferences withValue(
    NotificationSetting setting, {
    required bool isOn,
  }) => switch (setting) {
    NotificationSetting.published => copyWith(published: isOn),
    NotificationSetting.failed => copyWith(failed: isOn),
    NotificationSetting.reconnectReminders => copyWith(
      reconnectReminders: isOn,
    ),
    NotificationSetting.assisted => copyWith(assisted: isOn),
    NotificationSetting.weeklyPlan => copyWith(weeklyPlan: isOn),
  };
}
