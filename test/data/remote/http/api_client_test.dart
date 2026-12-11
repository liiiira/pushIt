import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/session_store.dart';

import 'fake_server.dart';

const _old = AuthTokens(access: 'access-1', refresh: 'refresh-1');
const _new = AuthTokens(access: 'access-2', refresh: 'refresh-2');

Map<String, Object?> _error(String code) => {
  'error': {'code': code, 'message': 'for logs'},
};

/// Signed in, with a Keystore that refuses to delete.
final class _BrokenKeystore implements SessionStore {
  new(this._tokens);

  final AuthTokens _tokens;

  @override
  Future<AuthTokens?> readTokens() async => _tokens;

  @override
  Future<void> writeTokens(AuthTokens tokens) async {}

  @override
  Future<Map<String, Object?>?> readUser() async => null;

  @override
  Future<void> writeUser(Map<String, Object?> json) async {}

  @override
  Future<void> clear() => throw Exception('Keystore refused');
}

void main() {
  late MemorySessionStore session;
  late FakeServer server;
  late ApiClient api;

  setUp(() async {
    session = MemorySessionStore();
    await session.writeTokens(_old);
    server = FakeServer((_) => (200, {'ok': true}));
    api = ApiClient(
      baseUrl: 'http://10.0.2.2:8000',
      session: session,
      adapter: server,
    );
  });

  tearDown(() => api.close());

  group('a request', () {
    test('goes to /api/v1/ with the bearer token and JSON', () async {
      final body = await api.post('auth/sign-out', body: {'refresh': 'r'});

      final request = server.requests.single;
      expect(
        request.uri.toString(),
        'http://10.0.2.2:8000/api/v1/auth/sign-out',
      );
      expect(request.method, 'POST');
      expect(request.headers['Authorization'], 'Bearer access-1');
      expect(request.contentType, startsWith('application/json'));
      expect(FakeServer.bodyOf(request), {'refresh': 'r'});
      expect(body, {'ok': true});
    });

    test('without authentication sends no token', () async {
      await api.post('auth/token', body: const {}, authenticated: false);

      expect(server.requests.single.headers['Authorization'], isNull);
    });

    test('passes query parameters and extra headers', () async {
      await api.get('posts', query: {'updated_since': 'x'});
      await api.post('posts', headers: {'Idempotency-Key': 'k-1'});

      expect(server.requests.first.uri.query, 'updated_since=x');
      expect(server.requests.last.headers['Idempotency-Key'], 'k-1');
    });

    test('returns null for an empty answer', () async {
      server.handle = (_) => (204, null);

      expect(await api.delete('me'), isNull);
    });
  });

  group('errors map to AppFailure (docs/API.md §2)', () {
    final cases = <(int, Map<String, Object?>?, Matcher)>[
      (404, _error('not_found'), isA<NotFoundFailure>()),
      (403, _error('limit_reached'), isA<LimitReachedFailure>()),
      (403, _error('forbidden'), isA<UnknownFailure>()),
      (400, _error('validation'), isA<ValidationFailure>()),
      (429, _error('throttled'), isA<UnknownFailure>()),
      (500, _error('server_error'), isA<UnknownFailure>()),
      (502, null, isA<UnknownFailure>()),
    ];
    for (final (status, body, failure) in cases) {
      test('$status ${body ?? 'without a body'}', () async {
        server.handle = (_) => (status, body);

        await expectLater(api.get('accounts'), throwsA(failure));
      });
    }

    test('an unknown failure keeps what the server said', () async {
      server.handle = (_) => (429, _error('throttled'));

      await expectLater(
        api.post('auth/verification/resend'),
        throwsA(
          isA<UnknownFailure>().having(
            (f) => f.cause,
            'cause',
            isA<ApiError>()
                .having((e) => e.status, 'status', 429)
                .having((e) => e.code, 'code', 'throttled'),
          ),
        ),
      );
    });

    for (final type in [
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.sendTimeout,
    ]) {
      test('$type is a NetworkFailure', () async {
        server.handle = (request) =>
            throw DioException(requestOptions: request, type: type);

        await expectLater(api.get('me'), throwsA(isA<NetworkFailure>()));
      });
    }
  });

  group('a 401', () {
    FakeReply expiredUntilRenewed(RequestOptions request) {
      if (request.uri.path == '/api/v1/auth/token/refresh') {
        return (200, {'access': _new.access, 'refresh': _new.refresh});
      }
      final renewed = request.headers['Authorization'] == 'Bearer access-2';
      return renewed ? (200, {'ok': true}) : (401, _error('unauthorized'));
    }

    test(
      'refreshes once, keeps the new pair and repeats the request',
      () async {
        server.handle = expiredUntilRenewed;

        expect(await api.get('me'), {'ok': true});

        final refresh = server.to('auth/token/refresh').single;
        expect(FakeServer.bodyOf(refresh), {'refresh': 'refresh-1'});
        expect(refresh.headers['Authorization'], isNull);
        expect(await session.readTokens(), _new);
        expect(server.to('me'), hasLength(2));
      },
    );

    test('from parallel requests refreshes only once', () async {
      server.handle = expiredUntilRenewed;

      await Future.wait([api.get('me'), api.get('accounts'), api.get('usage')]);

      expect(server.to('auth/token/refresh'), hasLength(1));
    });

    test('after another request already refreshed just repeats', () async {
      server.handle = expiredUntilRenewed;
      await api.get('me');
      await session.writeTokens(_new);

      server.handle = (request) =>
          request.headers['Authorization'] == 'Bearer access-2'
          ? (200, {'ok': true})
          : (401, _error('unauthorized'));
      await api.get('accounts');

      expect(server.to('auth/token/refresh'), hasLength(1));
    });

    test('ends the session when the refresh is refused', () async {
      server.handle = (_) => (401, _error('unauthorized'));
      final ended = expectLater(api.sessionEnded, emits(anything));

      await expectLater(api.get('me'), throwsA(isA<UnknownFailure>()));

      await ended;
      expect(await session.readTokens(), isNull);
      expect(server.to('auth/token/refresh'), hasLength(1));
    });

    test('keeps the tokens when the refresh cannot reach the server', () async {
      server.handle = (request) => request.uri.path.endsWith('/refresh')
          ? throw noConnection(request)
          : (401, _error('unauthorized'));

      await expectLater(api.get('me'), throwsA(isA<NetworkFailure>()));

      expect(await session.readTokens(), _old);
    });

    test('without tokens is not refreshed, and the session is over', () async {
      await session.clear();
      server.handle = (_) => (401, _error('unauthorized'));
      final ended = expectLater(api.sessionEnded, emits(anything));

      await expectLater(api.get('me'), throwsA(isA<UnknownFailure>()));

      await ended;
      expect(server.to('auth/token/refresh'), isEmpty);
    });

    test('ends the session even when the phone cannot delete it', () async {
      api.close();
      api = ApiClient(
        baseUrl: 'http://10.0.2.2:8000',
        session: _BrokenKeystore(_old),
        adapter: server,
      );
      server.handle = (_) => (401, _error('unauthorized'));
      final ended = expectLater(api.sessionEnded, emits(anything));

      await expectLater(api.get('me'), throwsA(isA<UnknownFailure>()));

      await ended;
    });

    test('an unauthenticated request never ends the session', () async {
      server.handle = (_) => (401, _error('unauthorized'));
      var ended = false;
      api.sessionEnded.listen((_) => ended = true);

      await expectLater(
        api.post('auth/token', authenticated: false),
        throwsA(isA<UnknownFailure>()),
      );
      await pumpEventQueue();

      expect(ended, isFalse);
    });
  });
}
