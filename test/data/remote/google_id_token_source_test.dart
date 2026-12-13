import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/google_id_token_source.dart';

/// The device's Google sign-in (Credential Manager): gives [idToken], or
/// throws [error]. Keeps what it was set up with and how often it was asked.
final class _Platform extends GoogleSignInPlatform {
  String? idToken = 'google-id-token';
  Exception? error;
  Exception? initError;
  final List<InitParameters> inits = [];
  int authentications = 0;

  @override
  Future<void> init(InitParameters params) async {
    inits.add(params);
    if (initError case final initError?) throw initError;
  }

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    authentications++;
    if (error case final error?) throw error;
    return AuthenticationResults(
      user: const GoogleSignInUserData(email: 'lyes@example.com', id: '42'),
      authenticationTokens: AuthenticationTokenData(idToken: idToken),
    );
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) => throw UnimplementedError();

  @override
  bool authorizationRequiresUserInteraction() => throw UnimplementedError();

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) => throw UnimplementedError();

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) => throw UnimplementedError();

  @override
  Future<void> signOut(SignOutParams params) => throw UnimplementedError();

  @override
  Future<void> disconnect(DisconnectParams params) =>
      throw UnimplementedError();
}

const _webClientId = '123-web.apps.googleusercontent.com';

void main() {
  late _Platform platform; // fresh for each test

  setUp(() => GoogleSignInPlatform.instance = platform = _Platform());

  test("gives Google's ID token for the API's Web client", () async {
    final source = GoogleSignInIdTokens(serverClientId: _webClientId);

    expect(await source.idToken(), 'google-id-token');
    expect(platform.inits.single.serverClientId, _webClientId);
  });

  test('sets Google sign-in up once, however often it is asked', () async {
    final source = GoogleSignInIdTokens(serverClientId: _webClientId);

    await source.idToken();
    await source.idToken();

    expect(platform.inits, hasLength(1));
    expect(platform.authentications, 2);
  });

  test('a failed set-up is tried again on the next sign-in', () async {
    // Google Play services updating, say: it works a moment later.
    platform.initError = PlatformException(code: 'unavailable');
    final source = GoogleSignInIdTokens(serverClientId: _webClientId);

    await expectLater(source.idToken(), throwsA(isA<UnknownFailure>()));
    platform.initError = null;

    expect(await source.idToken(), 'google-id-token');
    expect(platform.inits, hasLength(2));
  });

  test('closing the account chooser is a cancel, not an error', () async {
    platform.error = const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
    );

    await expectLater(
      GoogleSignInIdTokens(serverClientId: _webClientId).idToken(),
      throwsA(const CanceledFailure()),
    );
  });

  for (final (what, error) in [
    (
      'a misconfigured client',
      const GoogleSignInException(
        code: GoogleSignInExceptionCode.clientConfigurationError,
      ),
    ),
    (
      'an interrupted sign-in',
      const GoogleSignInException(code: GoogleSignInExceptionCode.interrupted),
    ),
    ('a broken channel', PlatformException(code: 'channel-error')),
  ]) {
    test('$what is an unknown failure', () async {
      platform.error = error;

      await expectLater(
        GoogleSignInIdTokens(serverClientId: _webClientId).idToken(),
        throwsA(UnknownFailure(error)),
      );
    });
  }

  test('an account without an ID token is an unknown failure', () async {
    platform.idToken = null;

    await expectLater(
      GoogleSignInIdTokens(serverClientId: _webClientId).idToken(),
      throwsA(isA<UnknownFailure>()),
    );
  });

  test('without the Web client id, Google sign-in is unavailable', () async {
    final source = GoogleIdTokenSource.forServer('');

    expect(source, isA<GoogleSignInUnavailable>());
    await expectLater(source.idToken(), throwsA(isA<UnknownFailure>()));
  });

  test('with the Web client id, it signs in with Google', () {
    expect(
      GoogleIdTokenSource.forServer(_webClientId),
      isA<GoogleSignInIdTokens>(),
    );
  });
}
