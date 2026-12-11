import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/google_id_token_source.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_auth_repository.dart';
import 'package:pushit/domain/domain.dart';

import 'http/fake_server.dart';

const _tokens = AuthTokens(access: 'access-1', refresh: 'refresh-1');

Map<String, Object?> _userJson({
  bool verified = true,
  String name = 'Lyes B.',
}) => {
  'id': 'u-1',
  'name': name,
  'email': 'lyes@example.com',
  'is_email_verified': verified,
};

Map<String, Object?> _signedIn({bool verified = true}) => {
  'access': 'access-9',
  'refresh': 'refresh-9',
  'user': _userJson(verified: verified),
};

User _user({bool verified = true, String name = 'Lyes B.'}) => User(
  id: 'u-1',
  name: name,
  email: 'lyes@example.com',
  isEmailVerified: verified,
);

/// The phone's Keystore refusing to delete: seen on some devices after an
/// update or a reinstall.
final class _BrokenKeystore implements SessionStore {
  final MemorySessionStore _memory = MemorySessionStore();

  @override
  Future<AuthTokens?> readTokens() => _memory.readTokens();

  @override
  Future<void> writeTokens(AuthTokens tokens) => _memory.writeTokens(tokens);

  @override
  Future<Map<String, Object?>?> readUser() => _memory.readUser();

  @override
  Future<void> writeUser(Map<String, Object?> json) => _memory.writeUser(json);

  @override
  Future<void> clear() => throw Exception('Keystore refused');
}

final class _Google implements GoogleIdTokenSource {
  @override
  Future<String> idToken() async => 'google-id-token';
}

void main() {
  late SessionStore session;
  late FakeServer server;
  late ApiClient api;
  late RefreshBus bus;
  late RemoteAuthRepository repository;

  RemoteAuthRepository build({
    GoogleIdTokenSource? google,
    Future<String?> Function()? pushToken,
  }) => RemoteAuthRepository(
    api: api,
    session: session,
    refreshBus: bus,
    timeZone: () async => 'Africa/Algiers',
    google: google ?? const GoogleSignInUnavailable(),
    pushToken: pushToken ?? () async => null,
  );

  setUp(() {
    session = MemorySessionStore();
    server = FakeServer((_) => (200, _userJson()));
    api = ApiClient(baseUrl: 'http://api', session: session, adapter: server);
    bus = RefreshBus();
    repository = build();
  });

  tearDown(() async {
    api.close();
    await bus.dispose();
  });

  Future<void> signedInAs(Map<String, Object?> user) async {
    await session.writeTokens(_tokens);
    await session.writeUser(user);
  }

  group('watchUser', () {
    test('starts signed out without asking the server', () async {
      expect(await repository.watchUser().first, isNull);
      await pumpEventQueue();
      expect(server.requests, isEmpty);
    });

    test('starts from the stored user, then the server says', () async {
      await signedInAs(_userJson(verified: false));

      await expectLater(
        repository.watchUser(),
        emitsInOrder([_user(verified: false), _user()]),
      );
      expect(server.to('me'), hasLength(1));
    });

    test('keeps the stored user offline and never emits an error', () async {
      await signedInAs(_userJson());
      server.handle = (request) => throw noConnection(request);
      final events = <Object?>[];
      final errors = <Object>[];

      final subscription = repository.watchUser().listen(
        events.add,
        onError: errors.add,
      );
      await pumpEventQueue();
      await subscription.cancel();

      expect(events, [_user()]);
      expect(errors, isEmpty);
    });

    test('emits null when the server refuses the session', () async {
      await signedInAs(_userJson());
      server.handle = (_) => (
        401,
        {
          'error': {'code': 'unauthorized'},
        },
      );

      await expectLater(repository.watchUser(), emitsInOrder([_user(), null]));
      expect(await session.readTokens(), isNull);
    });

    test('asks the server again when the app comes back', () async {
      await signedInAs(_userJson());
      final users = repository.watchUser().take(3).toList();
      await pumpEventQueue();

      server.handle = (_) => (200, _userJson(name: 'Lyes'));
      bus.signal(RefreshReason.resumed);

      expect(await users, [_user(), _user(), _user(name: 'Lyes')]);
    });
  });

  group('signIn', () {
    test('sends the pair without a token and keeps the session', () async {
      server.handle = (_) => (200, _signedIn());
      final users = repository.watchUser().take(2).toList();

      await repository.signIn(
        email: ' lyes@example.com ',
        password: 'pw-12345',
      );

      final request = server.to('auth/token').single;
      expect(FakeServer.bodyOf(request), {
        'email': 'lyes@example.com',
        'password': 'pw-12345',
      });
      expect(request.headers['Authorization'], isNull);
      expect(
        await session.readTokens(),
        const AuthTokens(access: 'access-9', refresh: 'refresh-9'),
      );
      expect(await session.readUser(), _userJson());
      expect(await users, [null, _user()]);
    });

    test('a wrong pair is a ValidationFailure and stays signed out', () async {
      server.handle = (_) => (
        400,
        {
          'error': {'code': 'validation'},
        },
      );

      await expectLater(
        repository.signIn(email: 'lyes@example.com', password: 'nope'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await session.readTokens(), isNull);
    });
  });

  test('register sends the device time zone and signs in unverified', () async {
    server.handle = (_) => (201, _signedIn(verified: false));

    await repository.register(
      name: 'Lyes B.',
      email: 'lyes@example.com',
      password: 'pw-12345',
    );

    expect(FakeServer.bodyOf(server.to('auth/register').single), {
      'name': 'Lyes B.',
      'email': 'lyes@example.com',
      'password': 'pw-12345',
      'time_zone': 'Africa/Algiers',
    });
    expect(await repository.watchUser().first, _user(verified: false));
  });

  group('signInWithGoogle', () {
    test("sends Google's ID token with the time zone", () async {
      repository = build(google: _Google());
      server.handle = (_) => (200, _signedIn());

      await repository.signInWithGoogle();

      expect(FakeServer.bodyOf(server.to('auth/google').single), {
        'id_token': 'google-id-token',
        'time_zone': 'Africa/Algiers',
      });
      expect(await repository.watchUser().first, _user());
    });

    test('without Google sign-in set up fails before the server', () async {
      await expectLater(
        repository.signInWithGoogle(),
        throwsA(isA<UnknownFailure>()),
      );
      expect(server.requests, isEmpty);
    });
  });

  test('resendVerification asks as the signed-in user', () async {
    await signedInAs(_userJson(verified: false));
    server.handle = (_) => (204, null);

    await repository.resendVerification();

    final request = server.to('auth/verification/resend').single;
    expect(request.headers['Authorization'], 'Bearer access-1');
  });

  test('sendPasswordReset sends the email without a token', () async {
    server.handle = (_) => (204, null);

    await repository.sendPasswordReset(email: ' lyes@example.com ');

    final request = server.to('auth/password-reset').single;
    expect(FakeServer.bodyOf(request), {'email': 'lyes@example.com'});
    expect(request.headers['Authorization'], isNull);
  });

  group('signOut', () {
    test('ends the refresh token and forgets the session', () async {
      await signedInAs(_userJson());
      server.handle = (_) => (204, null);

      await repository.signOut();

      expect(FakeServer.bodyOf(server.to('auth/sign-out').single), {
        'refresh': 'refresh-1',
      });
      expect(await session.readTokens(), isNull);
      expect(await repository.watchUser().first, isNull);
    });

    test('stops this device getting the creator pushes', () async {
      repository = build(pushToken: () async => 'phone-token');
      await signedInAs(_userJson());
      server.handle = (_) => (204, null);

      await repository.signOut();

      expect(FakeServer.bodyOf(server.to('auth/sign-out').single), {
        'refresh': 'refresh-1',
        'fcm_token': 'phone-token',
      });
    });

    test(
      'signs out on the device even when the server is unreachable',
      () async {
        await signedInAs(_userJson());
        server.handle = (request) => throw noConnection(request);

        await repository.signOut();

        expect(await session.readTokens(), isNull);
        expect(await repository.watchUser().first, isNull);
      },
    );

    test(
      'is signed out before the push token or the server is asked',
      () async {
        User? whenAsked = _user();
        repository = build(
          pushToken: () async {
            whenAsked = await repository.watchUser().first;
            return 'phone-token';
          },
        );
        await signedInAs(_userJson());
        server.handle = (_) => (204, null);

        await repository.signOut();

        expect(whenAsked, isNull);
        expect(server.to('auth/sign-out'), hasLength(1));
      },
    );

    test(
      'reaches sign-in even when the phone cannot delete the session',
      () async {
        session = _BrokenKeystore();
        api = ApiClient(
          baseUrl: 'http://api',
          session: session,
          adapter: server,
        );
        repository = build(pushToken: () => throw Exception('no Firebase'));
        await signedInAs(_userJson());
        expect(await repository.watchUser().first, isNotNull);
        server.handle = (_) => (204, null);

        await repository.signOut();

        expect(await repository.watchUser().first, isNull);
      },
    );
  });

  group('deleteAccount', () {
    test('deletes the account, then signs out', () async {
      await signedInAs(_userJson());
      server.handle = (_) => (204, null);

      await repository.deleteAccount();

      expect(server.to('me').single.method, 'DELETE');
      expect(await session.readTokens(), isNull);
      expect(await repository.watchUser().first, isNull);
    });

    test(
      'reaches sign-in even when the phone cannot delete the session',
      () async {
        session = _BrokenKeystore();
        api = ApiClient(
          baseUrl: 'http://api',
          session: session,
          adapter: server,
        );
        repository = build();
        await signedInAs(_userJson());
        server.handle = (_) => (204, null);

        await repository.deleteAccount();

        expect(await repository.watchUser().first, isNull);
      },
    );

    test('keeps the session when the server could not delete', () async {
      await signedInAs(_userJson());
      server.handle = (request) => request.method == 'DELETE'
          ? throw DioException(
              requestOptions: request,
              type: DioExceptionType.connectionError,
            )
          : (200, _userJson());

      await expectLater(
        repository.deleteAccount(),
        throwsA(isA<NetworkFailure>()),
      );
      expect(await session.readTokens(), _tokens);
    });
  });
}
