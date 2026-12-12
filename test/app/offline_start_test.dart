import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/data/local/post_cache.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_accounts_repository.dart';
import 'package:pushit/data/remote/remote_auth_repository.dart';
import 'package:pushit/data/remote/remote_posts_repository.dart';
import 'package:pushit/data/remote/remote_subscription_repository.dart';
import 'package:pushit/features/home/presentation/cubit/home_cubit.dart';

import '../data/local/memory_value_caches.dart';
import '../data/remote/http/fake_server.dart';
import '../helpers/helpers.dart';

/// The posts kept for one user: an empty list is enough for Home.
final class _KeptPosts implements PostCache {
  @override
  Future<List<Map<String, Object?>>?> read(String userId) async =>
      userId == 'u1' ? [] : null;

  @override
  Future<void> write(String userId, List<Map<String, Object?>> posts) async {}

  @override
  Future<void> clear() async {}
}

void main() {
  test('Home opens offline from what the phone kept (W2)', () async {
    final session = MemorySessionStore();
    await session.writeTokens(const AuthTokens(access: 'a', refresh: 'r'));
    await session.writeUser({
      'id': 'u1',
      'name': 'Lyes',
      'email': 'l@x.io',
      'is_email_verified': true,
    });
    final server = FakeServer((request) => throw noConnection(request));
    final api = ApiClient(
      baseUrl: 'http://api',
      session: session,
      adapter: server,
    );
    final bus = RefreshBus();
    addTearDown(api.close);
    addTearDown(bus.dispose);
    final caches = MemoryValueCaches();
    caches.saved['accounts'] = {
      'u1': [
        {
          'id': 'a1',
          'platform': 'tiktok',
          'handle': '',
          'label': 'TikTok',
          'account_type': '',
          'mode': 'assisted',
          'health': 'connected',
          'sign_in_expires_at': null,
        },
      ],
    };
    caches.saved['subscription'] = {
      'u1': {
        'plan': {
          'tier': 'free',
          'monthly_price_usd': 0,
          'yearly_price_usd': 0,
          'account_limit': 2,
          'monthly_post_limit': 10,
          'has_statistics': false,
          'has_x': false,
          'has_caption_variants': false,
        },
        'period': null,
        'renews_on': null,
      },
    };
    final auth = RemoteAuthRepository(
      api: api,
      session: session,
      refreshBus: bus,
      timeZone: () async => 'UTC',
    );
    final clock = FixedClock(testNow);
    final posts = RemotePostsRepository(
      api: api,
      clock: clock,
      refreshBus: bus,
      users: auth.watchUser(),
      cache: _KeptPosts(),
    );
    final accounts = RemoteAccountsRepository(
      api: api,
      refreshBus: bus,
      users: auth.watchUser(),
      keep: caches.named,
    );
    final subscription = RemoteSubscriptionRepository(
      api: api,
      refreshBus: bus,
      users: auth.watchUser(),
      keep: caches.named,
    );
    // As in the app: the assisted reminders watch the posts from the start,
    // before the stored user is read; Home comes later.
    final reminders = posts.watchPosts().listen((_) {}, onError: (Object _) {});
    addTearDown(reminders.cancel);
    await pumpEventQueue();
    final home = HomeCubit(
      posts: posts,
      accounts: accounts,
      subscription: subscription,
      auth: auth,
      clock: clock,
      ticks: () => const Stream.empty(),
    );
    addTearDown(home.close);

    home.started();
    await pumpEventQueue();

    expect(home.state.failure, isNull);
    expect(home.state.status, ViewStatus.ready);
  });
}
