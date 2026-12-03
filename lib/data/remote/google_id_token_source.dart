import 'package:pushit/core/failures.dart';

/// Gets a Google ID token on the device, for "Continue with Google".
/// `RemoteAuthRepository` sends it to the API, which checks it.
abstract interface class GoogleIdTokenSource {
  /// Throws an [AppFailure] when Google sign-in fails or is cancelled.
  Future<String> idToken();
}

/// Until the OAuth client ids exist (docs/PLAN.md, Phase 3): Google sign-in
/// fails before reaching the API.
final class GoogleSignInUnavailable implements GoogleIdTokenSource {
  const new();

  @override
  Future<String> idToken() async =>
      throw const UnknownFailure('Google sign-in is not set up yet');
}
