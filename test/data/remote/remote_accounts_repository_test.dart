import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/oauth_browser.dart';
import 'package:pushit/data/remote/remote_accounts_repository.dart';
import 'package:pushit/domain/domain.dart';

import '../local/memory_value_caches.dart';
import 'http/fake_server.dart';

Map<String, Object?> _account(
  String id,
  String platform, {
  String mode = 'automatic',
}) => {
  'id': id,
  'platform': platform,
  'handle': mode == 'assisted' ? '' : '@me',
  'label': 'Me',
  'account_type': mode == 'assisted' ? '' : 'channel',
  'mode': mode,
  'health': 'connected',
  'sign_in_expires_at': null,
};

const _consent = 'http://api/oauth/sandbox/consent?state=s1';

/// The Custom Tab: answers with a scripted return link, or throws.
final class _Browser implements OAuthBrowser {
  String back = 'pushit://oauth?result=r1';
  AppFailure? fails;
  final List<Uri> opened = [];

  @override
  Future<Uri> open(Uri page) async {
    opened.add(page);
    if (fails case final failure?) throw failure;
    return Uri.parse(back);
  }
}

const _lyes = User(
  id: 'u1',
  name: 'Lyes',
  email: 'l@x.io',
  isEmailVerified: true,
);

void main() {
  late List<Map<String, Object?>> stored; // what GET accounts answers
  late Map<String, FakeReply> replies; // other paths, by "METHOD path"
  late FakeServer server;
  late ApiClient api;
  late RefreshBus bus;
  late StreamController<User?> users;
  late _Browser browser;
  late RemoteAccountsRepository repository;

  setUp(() async {
    stored = [];
    replies = {};
    server = FakeServer((request) {
      final path = request.uri.path.replaceFirst('/api/v1/', '');
      if (request.method == 'GET' && path == 'accounts') return (200, stored);
      return replies['${request.method} $path'] ?? (404, null);
    });
    final session = MemorySessionStore();
    await session.writeTokens(const AuthTokens(access: 'a', refresh: 'r'));
    api = ApiClient(baseUrl: 'http://api', session: session, adapter: server);
    bus = RefreshBus();
    users = StreamController.broadcast();
    browser = _Browser();
    repository = RemoteAccountsRepository(
      api: api,
      refreshBus: bus,
      users: users.stream,
      browser: browser,
    );
  });

  tearDown(() async {
    api.close();
    await bus.dispose();
    await users.close();
  });

  test('watchAccounts reads the accounts from the server', () async {
    stored = [_account('a1', 'youtube')];

    final accounts = await repository.watchAccounts().first;

    expect(accounts.single.platform, PlatformId.youtube);
    expect(accounts.single.health, AccountHealth.connected);
  });

  test('a start without network shows the accounts kept (I1)', () async {
    final caches = MemoryValueCaches();
    RemoteAccountsRepository start() => RemoteAccountsRepository(
      api: api,
      refreshBus: bus,
      users: users.stream,
      keep: caches.named,
    );
    stored = [_account('a1', 'tiktok', mode: 'assisted')];
    final online = start();
    users.add(_lyes);
    await pumpEventQueue();
    await online.watchAccounts().first;
    await pumpEventQueue();

    server.handle = (request) => throw noConnection(request);
    final restarted = start();
    users.add(_lyes);
    await pumpEventQueue();

    final accounts = await restarted.watchAccounts().first;
    expect(accounts.single.platform, PlatformId.tiktok);
    expect(accounts.single.mode, AccountMode.assisted);
  });

  test('an assisted account is added at once, then listed', () async {
    replies['POST accounts/connect'] = (
      201,
      _account('a2', 'instagram', mode: 'assisted'),
    );
    final watched = repository.watchAccounts().take(2).toList();
    await pumpEventQueue();
    stored = [_account('a2', 'instagram', mode: 'assisted')];

    final account = await repository.connect(
      PlatformId.instagram,
      AccountMode.assisted,
    );

    expect(FakeServer.bodyOf(server.to('accounts/connect').single), {
      'platform': 'instagram',
      'mode': 'assisted',
    });
    expect(account.mode, AccountMode.assisted);
    expect(browser.opened, isEmpty);
    expect((await watched).last.single.id, 'a2');
  });

  group('an automatic account', () {
    setUp(() {
      replies['POST accounts/connect'] = (200, {'authorization_url': _consent});
      replies['POST accounts/oauth/complete'] = (
        200,
        _account('a3', 'youtube'),
      );
    });

    test('signs in in the browser, then finishes with its result', () async {
      final account = await repository.connect(
        PlatformId.youtube,
        AccountMode.automatic,
      );

      expect(browser.opened.single.toString(), _consent);
      expect(FakeServer.bodyOf(server.to('accounts/oauth/complete').single), {
        'result': 'r1',
      });
      expect(account.id, 'a3');
    });

    test('the limit reached meanwhile is a LimitReachedFailure', () async {
      replies['POST accounts/oauth/complete'] = (
        403,
        {
          'error': {'code': 'limit_reached', 'message': 'Limit.'},
        },
      );

      await expectLater(
        repository.connect(PlatformId.youtube, AccountMode.automatic),
        throwsA(isA<LimitReachedFailure>()),
      );
    });

    test('back with denied or expired is an UnknownFailure', () async {
      for (final code in ['denied', 'expired']) {
        browser.back = 'pushit://oauth?error=$code';

        await expectLater(
          repository.connect(PlatformId.youtube, AccountMode.automatic),
          throwsA(
            isA<UnknownFailure>().having(
              (f) => '${f.cause}',
              'cause',
              'OAuthError($code)',
            ),
          ),
        );
      }
      expect(server.to('accounts/oauth/complete'), isEmpty);
    });

    test('closing the browser is a CanceledFailure', () async {
      browser.fails = const CanceledFailure();

      await expectLater(
        repository.connect(PlatformId.youtube, AccountMode.automatic),
        throwsA(isA<CanceledFailure>()),
      );
      expect(server.to('accounts/oauth/complete'), isEmpty);
    });
  });

  test('a refused connection never opens the browser', () async {
    replies['POST accounts/connect'] = (
      403,
      {
        'error': {'code': 'limit_reached', 'message': 'X needs a paid plan.'},
      },
    );

    await expectLater(
      repository.connect(PlatformId.x, AccountMode.automatic),
      throwsA(isA<LimitReachedFailure>()),
    );
    expect(browser.opened, isEmpty);
  });

  test('reconnect signs in again, then the list follows', () async {
    stored = [_account('a1', 'youtube')];
    final watched = repository.watchAccounts().take(2).toList();
    await pumpEventQueue();
    replies['POST accounts/a1/reconnect'] = (
      200,
      {'authorization_url': _consent},
    );
    replies['POST accounts/oauth/complete'] = (200, _account('a1', 'youtube'));

    await repository.reconnect('a1');

    expect(browser.opened, hasLength(1));
    expect(server.to('accounts/oauth/complete'), hasLength(1));
    expect(await watched, hasLength(2));
  });

  test('disconnect deletes, then the list follows', () async {
    stored = [_account('a1', 'youtube')];
    final watched = repository.watchAccounts().take(2).toList();
    await pumpEventQueue();
    replies['DELETE accounts/a1'] = (204, null);
    stored = [];

    await repository.disconnect('a1');

    expect(server.to('accounts/a1').single.method, 'DELETE');
    expect((await watched).last, isEmpty);
  });

  const tiktokOptions = {
    'username': 'lyes.makes',
    'nickname': 'Lyes makes',
    'privacy_options': ['onlyMe'],
    'comments_off': true,
    'duet_off': false,
    'stitch_off': false,
    'max_duration_ms': 300000,
  };

  test('tiktokCreator reads what the TikTok account may post', () async {
    replies['GET accounts/a1/tiktok'] = (200, tiktokOptions);

    final creator = await repository.tiktokCreator('a1');

    expect(creator.nickname, 'Lyes makes');
    expect(creator.privacyOptions, [TikTokPrivacy.onlyMe]);
    expect(creator.commentsOff, isTrue);
    expect(creator.maxDuration, const Duration(minutes: 5));
  });

  test('a TikTok account may have no longest video', () async {
    replies['GET accounts/a1/tiktok'] = (
      200,
      {...tiktokOptions, 'max_duration_ms': null},
    );

    expect((await repository.tiktokCreator('a1')).maxDuration, isNull);
  });
}
