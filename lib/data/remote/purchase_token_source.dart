import 'dart:math';

import 'package:pushit/core/failures.dart';

/// Buys a Google Play product on the device and gives its purchase token.
/// `RemoteSubscriptionRepository` sends the token to the API, which
/// verifies it (docs/API.md §4.3).
abstract interface class PurchaseTokenSource {
  /// Throws a [CanceledFailure] when the creator closes the purchase sheet,
  /// another [AppFailure] when the purchase fails.
  Future<String> purchaseToken(String productId);
}

/// Debug builds against a dev server with `BILLING_SANDBOX` on: a purchase
/// without Google Play. Production refuses these tokens.
final class SandboxPurchases implements PurchaseTokenSource {
  const new();

  static final _random = Random.secure();

  @override
  Future<String> purchaseToken(String productId) async {
    final id = [
      for (var i = 0; i < 16; i++) _random.nextInt(16).toRadixString(16),
    ].join();
    return 'sandbox-$id';
  }
}

/// Until Google Play billing is set up (docs/PLAN.md, Phase 3): a purchase
/// fails before reaching the API.
final class PurchasesUnavailable implements PurchaseTokenSource {
  const new();

  @override
  Future<String> purchaseToken(String productId) async =>
      throw const UnknownFailure('Google Play billing is not set up yet');
}

/// The purchases a remote build makes: in the sandbox for a debug build or a
/// demo build (`--dart-define=SANDBOX_PURCHASES=true`, against a demo server
/// with BILLING_SANDBOX on); none otherwise, until Google Play billing.
PurchaseTokenSource purchaseTokenSourceFor({
  required bool isDebug,
  required bool isDemo,
}) =>
    isDebug || isDemo ? const SandboxPurchases() : const PurchasesUnavailable();
