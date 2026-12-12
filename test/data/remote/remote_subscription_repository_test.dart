import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/purchase_token_source.dart';
import 'package:pushit/data/remote/remote_subscription_repository.dart';
import 'package:pushit/domain/domain.dart';

import '../local/memory_value_caches.dart';
import 'http/fake_server.dart';

Map<String, Object?> _plan(Plan plan) => {
  'tier': plan.tier.name,
  'monthly_price_usd': plan.monthlyPriceUsd,
  'yearly_price_usd': plan.yearlyPriceUsd,
  'account_limit': plan.accountLimit,
  'monthly_post_limit': plan.monthlyPostLimit,
  'has_statistics': plan.hasStatistics,
  'has_x': plan.hasX,
  'has_caption_variants': plan.hasCaptionVariants,
};

final Map<String, Object?> _free = {
  'plan': _plan(freePlan),
  'period': null,
  'renews_on': null,
};
final Map<String, Object?> _proYearly = {
  'plan': _plan(proPlan),
  'period': 'yearly',
  'renews_on': '2027-12-03',
};

/// Google Play's purchase sheet: a scripted token, or a failure.
final class _Purchases implements PurchaseTokenSource {
  AppFailure? fails;
  final List<String> asked = [];

  @override
  Future<String> purchaseToken(String productId) async {
    asked.add(productId);
    if (fails case final failure?) throw failure;
    return 'sandbox-t1';
  }
}

const _lyes = User(
  id: 'u1',
  name: 'Lyes',
  email: 'l@x.io',
  isEmailVerified: true,
);

void main() {
  late Map<String, Object?> subscription; // what GET subscription answers
  late Map<String, FakeReply> replies; // other paths, by "METHOD path"
  late FakeServer server;
  late ApiClient api;
  late RefreshBus bus;
  late StreamController<User?> users;
  late _Purchases purchases;
  late RemoteSubscriptionRepository repository;

  setUp(() async {
    subscription = _free;
    replies = {};
    server = FakeServer((request) {
      final path = request.uri.path.replaceFirst('/api/v1/', '');
      if (request.method == 'GET' && path == 'subscription') {
        return (200, subscription);
      }
      return replies['${request.method} $path'] ?? (404, null);
    });
    final session = MemorySessionStore();
    await session.writeTokens(const AuthTokens(access: 'a', refresh: 'r'));
    api = ApiClient(baseUrl: 'http://api', session: session, adapter: server);
    bus = RefreshBus();
    users = StreamController.broadcast();
    purchases = _Purchases();
    repository = RemoteSubscriptionRepository(
      api: api,
      refreshBus: bus,
      users: users.stream,
      purchases: purchases,
    );
  });

  tearDown(() async {
    api.close();
    await bus.dispose();
    await users.close();
  });

  test('a start without network shows the plan and usage kept (I1)', () async {
    final caches = MemoryValueCaches();
    RemoteSubscriptionRepository start() => RemoteSubscriptionRepository(
      api: api,
      refreshBus: bus,
      users: users.stream,
      keep: caches.named,
    );
    subscription = _proYearly;
    replies['GET usage'] = (
      200,
      {
        'posts_this_month': 3,
        'connected_accounts': 2,
        'resets_on': '2027-01-01',
      },
    );
    final online = start();
    users.add(_lyes);
    await pumpEventQueue();
    await online.watchSubscription().first;
    await online.watchUsage().first;
    await pumpEventQueue();

    server.handle = (request) => throw noConnection(request);
    final restarted = start();
    users.add(_lyes);
    await pumpEventQueue();

    expect((await restarted.watchSubscription().first).plan, proPlan);
    expect((await restarted.watchUsage().first).postsThisMonth, 3);
  });

  test('watchSubscription reads the plan in force', () async {
    subscription = _proYearly;

    expect(
      await repository.watchSubscription().first,
      Subscription(
        plan: proPlan,
        period: BillingPeriod.yearly,
        renewsOn: DateTime(2027, 12, 3),
      ),
    );
  });

  test(
    'the plan and the usage follow one single-listener user stream',
    () async {
      // RemoteAuthRepository.watchUser gives each caller its own stream.
      final single = StreamController<User?>();
      addTearDown(single.close);
      replies['GET usage'] = (
        200,
        {
          'posts_this_month': 0,
          'connected_accounts': 0,
          'resets_on': '2027-01-01',
        },
      );

      final both = RemoteSubscriptionRepository(
        api: api,
        refreshBus: bus,
        users: single.stream,
        purchases: purchases,
      );

      expect((await both.watchSubscription().first).plan, freePlan);
      expect((await both.watchUsage().first).resetsOn, DateTime(2027));
    },
  );

  test('watchUsage reads this month', () async {
    replies['GET usage'] = (
      200,
      {
        'posts_this_month': 3,
        'connected_accounts': 2,
        'resets_on': '2027-01-01',
      },
    );

    expect(
      await repository.watchUsage().first,
      Usage(postsThisMonth: 3, connectedAccounts: 2, resetsOn: DateTime(2027)),
    );
  });

  test('plans reads the catalogue from the server', () async {
    replies['GET plans'] = (200, [for (final plan in allPlans) _plan(plan)]);

    expect(await repository.plans(), allPlans);
  });

  group('purchase', () {
    setUp(() => replies['POST billing/purchases'] = (201, _proYearly));

    test(
      'buys the product on Google Play, then has the server verify it',
      () async {
        final watched = repository.watchSubscription().take(2).toList();
        await pumpEventQueue();
        subscription = _proYearly;

        await repository.purchase(PlanTier.pro, BillingPeriod.yearly);

        expect(purchases.asked, ['pushit_pro_yearly']);
        expect(FakeServer.bodyOf(server.to('billing/purchases').single), {
          'product_id': 'pushit_pro_yearly',
          'purchase_token': 'sandbox-t1',
        });
        expect((await watched).map((s) => s.plan.tier), [
          PlanTier.free,
          PlanTier.pro,
        ]);
      },
    );

    test('a closed purchase sheet sends nothing', () async {
      purchases.fails = const CanceledFailure();

      await expectLater(
        repository.purchase(PlanTier.pro, BillingPeriod.monthly),
        throwsA(isA<CanceledFailure>()),
      );
      expect(server.to('billing/purchases'), isEmpty);
    });

    test('a token the server refuses fails the purchase', () async {
      replies['POST billing/purchases'] = (
        400,
        {
          'error': {
            'code': 'validation',
            'message': 'Google Play could not verify this purchase.',
            'fields': {
              'purchase_token': ['unverified'],
            },
          },
        },
      );

      await expectLater(
        repository.purchase(PlanTier.studio, BillingPeriod.monthly),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('Free is left in Google Play, not bought', () async {
      await expectLater(
        repository.purchase(PlanTier.free, BillingPeriod.monthly),
        throwsA(isA<UnknownFailure>()),
      );
      expect(purchases.asked, isEmpty);
      expect(server.to('billing/purchases'), isEmpty);
    });
  });
}
