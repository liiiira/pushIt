import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';

/// What the app keeps between launches while signed in: the tokens, and the
/// last user the API returned, so the app opens signed in even offline.
abstract interface class SessionStore {
  Future<AuthTokens?> readTokens();

  Future<void> writeTokens(AuthTokens tokens);

  /// The user as the API sent it (`docs/api/examples/me.json`), or `null`.
  Future<Map<String, Object?>?> readUser();

  Future<void> writeUser(Map<String, Object?> json);

  /// Forgets the tokens and the user: the app is signed out.
  Future<void> clear();
}

/// The device's secure storage (the Android Keystore).
final class SecureSessionStore implements SessionStore {
  new([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _access = 'pushit.session.access';
  static const _refresh = 'pushit.session.refresh';
  static const _user = 'pushit.session.user';

  @override
  Future<AuthTokens?> readTokens() async {
    final access = await _storage.read(key: _access);
    final refresh = await _storage.read(key: _refresh);
    if (access == null || refresh == null) return null;
    return AuthTokens(access: access, refresh: refresh);
  }

  @override
  Future<void> writeTokens(AuthTokens tokens) async {
    await _storage.write(key: _access, value: tokens.access);
    await _storage.write(key: _refresh, value: tokens.refresh);
  }

  @override
  Future<Map<String, Object?>?> readUser() async {
    final json = await _storage.read(key: _user);
    if (json == null) return null;
    try {
      return jsonDecode(json) as Map<String, Object?>;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> writeUser(Map<String, Object?> json) =>
      _storage.write(key: _user, value: jsonEncode(json));

  /// Deletes each key even when another fails, then everything if one did.
  /// Never throws: some phones' Keystore refuses after an update or a
  /// reinstall, and signing out must still work.
  @override
  Future<void> clear() async {
    var failed = false;
    for (final key in const [_access, _refresh, _user]) {
      try {
        await _storage.delete(key: key);
      } on Object {
        failed = true;
      }
    }
    if (!failed) return;
    try {
      await _storage.deleteAll();
    } on Object {
      // Nothing more to try: the server refuses the ended tokens anyway.
    }
  }
}

/// Kept in memory only: tests, and nothing survives a restart.
final class MemorySessionStore implements SessionStore {
  AuthTokens? _tokens;
  Map<String, Object?>? _user;

  @override
  Future<AuthTokens?> readTokens() async => _tokens;

  @override
  Future<void> writeTokens(AuthTokens tokens) async => _tokens = tokens;

  @override
  Future<Map<String, Object?>?> readUser() async => _user;

  @override
  Future<void> writeUser(Map<String, Object?> json) async => _user = json;

  @override
  Future<void> clear() async {
    _tokens = null;
    _user = null;
  }
}
