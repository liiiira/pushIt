import 'package:pushit/core/failures.dart';
import 'package:pushit/data/local/value_cache.dart';
import 'package:pushit/data/remote/account_json.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/remote_cache.dart';
import 'package:pushit/data/remote/oauth_browser.dart';
import 'package:pushit/domain/domain.dart';

/// The creator's connected accounts over the API (docs/API.md §4.2).
///
/// An automatic connection signs in on the platform in the browser
/// ([OAuthBrowser]). The browser comes back with a one-time result, and the
/// app finishes the connection with it. The tokens stay on the server.
final class RemoteAccountsRepository implements AccountsRepository {
  new({
    required this._api,
    required RefreshBus refreshBus,
    required Stream<User?> users,
    this._browser = const WebAuthBrowser(),
    ValueCaches keep = keepNothing,
  }) {
    _accounts = RemoteCache(
      fetch: () => _api.get('accounts'),
      decode: (json) => decodeList(json, accountFromJson),
      refreshBus: refreshBus,
      users: users,
      kept: keep('accounts'),
    );
  }

  final ApiClient _api;
  final OAuthBrowser _browser;
  late final RemoteCache<List<ConnectedAccount>> _accounts;

  @override
  Stream<List<ConnectedAccount>> watchAccounts() => _accounts.watch();

  @override
  Future<ConnectedAccount> connect(
    PlatformId platform,
    AccountMode mode,
  ) async {
    final body = await _api.post(
      'accounts/connect',
      body: {'platform': platform.name, 'mode': mode.name},
    );
    final account = switch (body) {
      {'authorization_url': final String page} => await _signIn(page),
      _ => decodeObject(body, accountFromJson),
    };
    await _accounts.refreshQuietly();
    return account;
  }

  @override
  Future<void> reconnect(String accountId) async {
    final body = await _api.post('accounts/$accountId/reconnect');
    await _signIn(
      decodeObject(body, (json) => json.string('authorization_url')),
    );
    await _accounts.refreshQuietly();
  }

  @override
  Future<void> disconnect(String accountId) async {
    await _api.delete('accounts/$accountId');
    await _accounts.refreshQuietly();
  }

  @override
  Future<TikTokCreator> tiktokCreator(String accountId) async {
    final body = await _api.get('accounts/$accountId/tiktok');
    return decodeObject<TikTokCreator>(body, tiktokCreatorFromJson);
  }

  /// Opens the consent page, then finishes the connection with the result
  /// the browser came back with.
  Future<ConnectedAccount> _signIn(String page) async {
    final back = await _browser.open(Uri.parse(page));
    final result = back.queryParameters['result'];
    if (result == null) {
      final code = back.queryParameters['error'] ?? 'unknown';
      throw UnknownFailure(OAuthError(code));
    }
    final body = await _api.post(
      'accounts/oauth/complete',
      body: {'result': result},
    );
    return decodeObject<ConnectedAccount>(body, accountFromJson);
  }
}

/// Why the browser came back without a result: `denied` or `expired`
/// (docs/API.md §4.2). Kept as an [UnknownFailure]'s cause, for logs.
final class OAuthError {
  const new(this.code);

  final String code;

  @override
  String toString() => 'OAuthError($code)';
}
