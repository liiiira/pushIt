import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/domain/domain.dart';

/// This device's push token on the server (docs/API.md §4.4, Push).
final class RemotePushTokenRepository implements PushTokenRepository {
  const new(this._api);

  final ApiClient _api;

  @override
  Future<void> register(String token) async {
    await _api.post('devices', body: {'fcm_token': token});
  }
}
