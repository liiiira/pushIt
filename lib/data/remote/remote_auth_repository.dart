import 'dart:async';

import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/google_id_token_source.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/user_json.dart';
import 'package:pushit/domain/domain.dart';

/// Sign-in and the creator's account over the API (docs/API.md §4.1).
///
/// [watchUser] starts from the user stored on the device, so the app opens
/// signed in even offline, then asks the server. It never emits an error:
/// `AppAccessNotifier` would read one as signed out.
final class RemoteAuthRepository implements AuthRepository {
  new({
    required this._api,
    required this._session,
    required RefreshBus refreshBus,
    required this._timeZone,
    this._google = const GoogleSignInUnavailable(),
    this._pushToken = _noPushToken,
  }) {
    // The repository lives as long as the app; so do these.
    _api.sessionEnded.listen((_) => _set(null));
    refreshBus.signals.listen((_) => unawaited(_refreshUser()));
  }

  final ApiClient _api;
  final SessionStore _session;
  final Future<String> Function() _timeZone;
  final GoogleIdTokenSource _google;

  /// This device's push token, sent at sign-out so the device stops getting
  /// the creator's pushes.
  final Future<String?> Function() _pushToken;

  static Future<String?> _noPushToken() async => null;

  final StreamController<User?> _changes = StreamController.broadcast();
  Future<void>? _loading;
  User? _user;

  @override
  Stream<User?> watchUser() {
    late final StreamController<User?> controller;
    StreamSubscription<User?>? changes;
    controller = StreamController<User?>(
      onListen: () async {
        changes = _changes.stream.listen(controller.add);
        await (_loading ??= _load());
        if (!controller.hasListener) return;
        controller.add(_user);
        unawaited(_refreshUser());
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<void> signIn({required String email, required String password}) =>
      _signIn('auth/token', {'email': email.trim(), 'password': password});

  @override
  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    await _signIn('auth/register', {
      'name': name.trim(),
      'email': email.trim(),
      'password': password,
      'time_zone': await _timeZone(),
    });
  }

  @override
  Future<void> signInWithGoogle() async {
    final idToken = await _google.idToken();
    await _signIn('auth/google', {
      'id_token': idToken,
      'time_zone': await _timeZone(),
    });
  }

  @override
  Future<void> resendVerification() async {
    await _api.post('auth/verification/resend');
  }

  @override
  Future<void> sendPasswordReset({required String email}) async {
    await _api.post(
      'auth/password-reset',
      body: {'email': email.trim()},
      authenticated: false,
    );
  }

  /// Signs out on the device first, so the app reaches sign-in at once
  /// whatever the network or the phone's storage do; then tells the server.
  @override
  Future<void> signOut() async {
    AuthTokens? tokens;
    try {
      tokens = await _session.readTokens();
    } on Object {
      // Storage refused: there is nothing to tell the server.
    }
    await _forget();
    if (tokens == null) return;
    try {
      final pushToken = await _pushToken();
      await _api.post(
        'auth/sign-out',
        body: {'refresh': tokens.refresh, 'fcm_token': ?pushToken},
        authenticated: false,
      );
    } on Object {
      // The refresh token expires on its own; the device forgot it already.
    }
  }

  @override
  Future<void> deleteAccount() async {
    await _api.delete('me');
    await _forget();
  }

  Future<void> _signIn(String path, JsonMap body) async {
    final response = await _api.post(path, body: body, authenticated: false);
    final (tokens, userJson) = decodeObject(
      response,
      (json) => (tokensFromJson(json), json.object('user')),
    );
    final user = decodeObject(userJson, userFromJson);
    await _session.writeTokens(tokens);
    await _session.writeUser(userJson);
    _set(user);
  }

  Future<void> _load() async {
    final tokens = await _session.readTokens();
    final stored = await _session.readUser();
    if (tokens == null || stored == null) return;
    try {
      _user = decodeObject(stored, userFromJson);
    } on AppFailure {
      // A stored user the app no longer reads: ask the server instead.
    }
  }

  Future<void> _refreshUser() async {
    if (await _session.readTokens() == null) return;
    try {
      final json = await _api.get('me');
      final user = decodeObject(json, userFromJson);
      await _session.writeUser(json! as JsonMap);
      _set(user);
    } on AppFailure {
      // Offline or a server error: keep the user the app has. A refused
      // session arrives through ApiClient.sessionEnded instead.
    }
  }

  /// Signed out even if the phone's storage refuses to delete the session:
  /// a token left behind is refused by the server once it ends.
  Future<void> _forget() async {
    try {
      await _session.clear();
    } on Object {
      // Signing out must not depend on the Keystore.
    } finally {
      _set(null);
    }
  }

  void _set(User? user) {
    _loading ??= Future.value();
    _user = user;
    _changes.add(user);
  }
}
