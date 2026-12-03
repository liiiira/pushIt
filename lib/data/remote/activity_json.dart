import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// `docs/api/examples/activity_list.json`, one item.
ActivityItem activityItemFromJson(JsonMap json) => ActivityItem(
  id: json.string('id'),
  kind: json.named('kind', ActivityKind.values),
  occurredAt: json.time('occurred_at'),
  postId: json.stringOrNull('post_id'),
  postTitle: json.stringOrNull('post_title'),
  platform: json.namedOrNull('platform', PlatformId.values),
  platformCount: json.integerOrNull('platform_count'),
);

/// `docs/api/examples/settings_notifications.json`.
NotificationPreferences preferencesFromJson(JsonMap json) =>
    NotificationPreferences(
      published: json.boolean('published'),
      failed: json.boolean('failed'),
      reconnectReminders: json.boolean('reconnect_reminders'),
      assisted: json.boolean('assisted'),
      weeklyPlan: json.boolean('weekly_plan'),
    );

JsonMap preferencesToJson(NotificationPreferences preferences) => {
  'published': preferences.published,
  'failed': preferences.failed,
  'reconnect_reminders': preferences.reconnectReminders,
  'assisted': preferences.assisted,
  'weekly_plan': preferences.weeklyPlan,
};
