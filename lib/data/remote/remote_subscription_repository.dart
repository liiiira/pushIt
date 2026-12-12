import 'package:pushit/core/failures.dart';
import 'package:pushit/data/local/value_cache.dart';
import 'package:pushit/data/remote/billing_json.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/remote_cache.dart';
import 'package:pushit/data/remote/purchase_token_source.dart';
import 'package:pushit/domain/domain.dart';

/// The plan, its usage and purchases over the API (docs/API.md §4.3).
///
/// A purchase happens on Google Play ([PurchaseTokenSource]); the server
/// verifies its token and starts the plan. Leaving a paid plan happens in
/// Google Play's subscription settings, so Free is never bought.
final class RemoteSubscriptionRepository implements SubscriptionRepository {
  new({
    required this._api,
    required RefreshBus refreshBus,
    required Stream<User?> users,
    this._purchases = const PurchasesUnavailable(),
    ValueCaches keep = keepNothing,
  }) {
    // Two caches follow the user; [users] may allow a single listener.
    final userChanges = users.asBroadcastStream();
    _subscription = RemoteCache(
      fetch: () => _api.get('subscription'),
      decode: (json) => decodeObject<Subscription>(json, subscriptionFromJson),
      refreshBus: refreshBus,
      users: userChanges,
      kept: keep('subscription'),
    );
    _usage = RemoteCache(
      fetch: () => _api.get('usage'),
      decode: (json) => decodeObject<Usage>(json, usageFromJson),
      refreshBus: refreshBus,
      users: userChanges,
      kept: keep('usage'),
    );
  }

  final ApiClient _api;
  final PurchaseTokenSource _purchases;
  late final RemoteCache<Subscription> _subscription;
  late final RemoteCache<Usage> _usage;

  @override
  Stream<Subscription> watchSubscription() => _subscription.watch();

  @override
  Stream<Usage> watchUsage() => _usage.watch();

  @override
  Future<List<Plan>> plans() async =>
      decodeList(await _api.get('plans'), planFromJson);

  @override
  Future<void> purchase(PlanTier tier, BillingPeriod period) async {
    if (tier == PlanTier.free) {
      throw const UnknownFailure('Free is chosen in Google Play');
    }
    final productId = productIdFor(tier, period);
    final token = await _purchases.purchaseToken(productId);
    await _api.post(
      'billing/purchases',
      body: {'product_id': productId, 'purchase_token': token},
    );
    await _subscription.refreshQuietly();
  }
}
