import 'package:pushit/data/remote/activity_json.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// Which pushes the creator wants, kept on the server (docs/API.md §4.4),
/// which decides what to send.
final class RemoteNotificationSettingsRepository
    implements NotificationSettingsRepository {
  const new(this._api);

  final ApiClient _api;

  @override
  Future<NotificationPreferences> load() async =>
      decodeObject<NotificationPreferences>(
        await _api.get('settings/notifications'),
        preferencesFromJson,
      );

  @override
  Future<void> save(NotificationPreferences preferences) async {
    await _api.put(
      'settings/notifications',
      body: preferencesToJson(preferences),
    );
  }
}
