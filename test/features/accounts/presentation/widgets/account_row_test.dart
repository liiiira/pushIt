import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/widgets/account_row.dart';

import '../../../../helpers/helpers.dart';

const _assisted = ConnectedAccount(
  id: 'ig',
  platform: PlatformId.instagram,
  handle: '',
  label: '',
  accountType: 'personal',
  mode: AccountMode.assisted,
  health: AccountHealth.connected,
);

void main() {
  testWidgets('an account without a name shows its mode alone (M1)', (
    tester,
  ) async {
    await tester.pumpApp(
      Scaffold(
        body: AccountRow(account: _assisted, onTap: () {}, onReconnect: () {}),
      ),
    );

    expect(find.text('Assisted'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
  });

  testWidgets('an account with a name shows it before its mode', (
    tester,
  ) async {
    await tester.pumpApp(
      Scaffold(
        body: AccountRow(
          account: _assisted.copyWith(handle: '@lyes.makes'),
          onTap: () {},
          onReconnect: () {},
        ),
      ),
    );

    expect(find.text('@lyes.makes · Assisted'), findsOneWidget);
  });
}
