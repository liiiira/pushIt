import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/purchase_token_source.dart';

void main() {
  test('the sandbox gives a new sandbox token for every purchase', () async {
    const sandbox = SandboxPurchases();

    final first = await sandbox.purchaseToken('pushit_pro_monthly');
    final second = await sandbox.purchaseToken('pushit_pro_monthly');

    expect(first, startsWith('sandbox-'));
    expect(second, startsWith('sandbox-'));
    expect(first, isNot(second));
  });

  test('until Google Play billing is set up, a purchase fails', () async {
    await expectLater(
      const PurchasesUnavailable().purchaseToken('pushit_pro_monthly'),
      throwsA(isA<UnknownFailure>()),
    );
  });

  test('debug builds and demo builds buy in the sandbox; others cannot', () {
    expect(
      purchaseTokenSourceFor(isDebug: true, isDemo: false),
      isA<SandboxPurchases>(),
    );
    expect(
      purchaseTokenSourceFor(isDebug: false, isDemo: true),
      isA<SandboxPurchases>(),
    );
    expect(
      purchaseTokenSourceFor(isDebug: false, isDemo: false),
      isA<PurchasesUnavailable>(),
    );
  });
}
