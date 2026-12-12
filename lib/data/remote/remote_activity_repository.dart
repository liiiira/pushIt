import 'package:pushit/data/local/value_cache.dart';
import 'package:pushit/data/remote/activity_json.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/remote_cache.dart';
import 'package:pushit/domain/domain.dart';

/// The last 30 days of activity over the API (docs/API.md §4.4). It changes
/// on the server only, so it refreshes on [RefreshBus] signals: a push, or
/// the app coming back.
final class RemoteActivityRepository implements ActivityRepository {
  new({
    required ApiClient api,
    required RefreshBus refreshBus,
    required Stream<User?> users,
    ValueCaches keep = keepNothing,
  }) : _activity = RemoteCache(
         fetch: () => api.get('activity'),
         decode: (json) => decodeList(json, activityItemFromJson),
         refreshBus: refreshBus,
         users: users,
         kept: keep('activity'),
       );

  final RemoteCache<List<ActivityItem>> _activity;

  @override
  Stream<List<ActivityItem>> watchActivity() => _activity.watch();
}
