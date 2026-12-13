import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:pushit/core/failures.dart';

/// Gets a Google ID token on the device, for "Continue with Google".
/// `RemoteAuthRepository` sends it to the API, which checks it.
abstract interface class GoogleIdTokenSource {
  /// Google sign-in for the API whose Web OAuth client is [serverClientId]
  /// (`--dart-define=GOOGLE_SERVER_CLIENT_ID`), or [GoogleSignInUnavailable]
  /// without one, as in CI and fake builds.
  factory forServer(String serverClientId) => serverClientId.isEmpty
      ? const GoogleSignInUnavailable()
      : GoogleSignInIdTokens(serverClientId: serverClientId);

  /// Throws a [CanceledFailure] when the creator closes Google's account
  /// chooser, another [AppFailure] when Google sign-in fails.
  Future<String> idToken();
}

/// Android's Sign in with Google (Credential Manager), through
/// google_sign_in. The ID token's audience is the Web OAuth client the API
/// lists in `GOOGLE_CLIENT_IDS` (docs/BACKEND.md §6).
///
/// A wrong package name or signing certificate on the Android OAuth client
/// also arrives as a cancel: Credential Manager can't tell them apart.
final class GoogleSignInIdTokens implements GoogleIdTokenSource {
  new({required this._serverClientId});

  final String _serverClientId;

  /// google_sign_in is set up once, on the first sign-in, not at launch.
  Future<void>? _ready;

  @override
  Future<String> idToken() async {
    final google = GoogleSignIn.instance;
    try {
      await (_ready ??= _setUp(google));
      final account = await google.authenticate();
      return account.authentication.idToken ??
          (throw const UnknownFailure('Google gave no ID token'));
    } on GoogleSignInException catch (error) {
      throw error.code == GoogleSignInExceptionCode.canceled
          ? const CanceledFailure()
          : UnknownFailure(error);
    } on PlatformException catch (error) {
      throw UnknownFailure(error);
    }
  }

  /// A set-up that fails (Google Play services updating, say) is forgotten,
  /// so the next sign-in tries again instead of failing until a restart.
  Future<void> _setUp(GoogleSignIn google) async {
    try {
      await google.initialize(serverClientId: _serverClientId);
    } on Object {
      _ready = null;
      rethrow;
    }
  }
}

/// Until the Web OAuth client id is given: Google sign-in fails before
/// reaching the API.
final class GoogleSignInUnavailable implements GoogleIdTokenSource {
  const new();

  @override
  Future<String> idToken() async =>
      throw const UnknownFailure('Google sign-in is not set up');
}
