import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/activity_json.dart';
import 'package:pushit/domain/domain.dart';

import 'contract_cases.dart';

/// The backend checks its responses against the same example files.
void main() {
  test('activity_list.json decodes a post item and an account item', () {
    final [published, reconnect] = [
      for (final json in contractExampleList('activity_list.json'))
        activityItemFromJson(json),
    ];

    expect(published.kind, ActivityKind.published);
    expect(published.occurredAt, DateTime.utc(2026, 12, 2, 18).toLocal());
    expect(published.postId, isNotNull);
    expect(published.postTitle, 'Morning routine in 30 seconds');
    expect(published.platform, isNull);
    expect(published.platformCount, 3);
    expect(reconnect.kind, ActivityKind.reconnectNeeded);
    expect(reconnect.platform, PlatformId.youtube);
    expect(reconnect.postId, isNull);
    expect(reconnect.postTitle, isNull);
  });

  test('settings_notifications.json is the preferences, both ways', () {
    final json = contractExample('settings_notifications.json');

    final preferences = preferencesFromJson(json);

    expect(
      preferences,
      const NotificationPreferences(
        published: true,
        failed: true,
        reconnectReminders: true,
        assisted: true,
        weeklyPlan: false,
      ),
    );
    expect(preferencesToJson(preferences), json);
  });
}
