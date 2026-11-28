import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/features/accounts/presentation/pages/account_detail_page.dart';

import '../../../../helpers/helpers.dart';

Future<MockGoRouter> _pump(
  WidgetTester tester,
  String accountId, {
  Dependencies? dependencies,
  TestLayout? layout,
}) async {
  final router = MockGoRouter();
  when(router.canPop).thenReturn(true);
  await tester.pumpApp(
    AccountDetailPage(accountId: accountId),
    layout: layout,
    router: router,
    repositories: repositoryProvidersOf(dependencies ?? testDependencies()),
  );
  await tester.pump();
  return router;
}

void _expectRows(Map<String, String> rows) {
  for (final MapEntry(key: label, :value) in rows.entries) {
    expect(find.text(label), findsOneWidget, reason: label);
    expect(find.text(value), findsWidgets, reason: value);
  }
}

void main() {
  testAcrossLayouts('C4: an assisted account', (tester, layout) async {
    await _pump(tester, 'acc-instagram', layout: layout);

    expect(find.text('Instagram'), findsOneWidget);
    expect(find.text('@lyes.makes'), findsOneWidget);
    expect(find.text('Creator account'), findsOneWidget);
    _expectRows({
      'Mode': 'Assisted',
      'Health': 'Connected',
      'Sign-in expires': 'No sign-in',
      'Delete from pushIt': 'Assisted',
      'Statistics': 'Not available yet',
    });
    expect(
      find.text(
        'Assisted until Instagram approves pushIt. It then switches to '
        'Automatic by itself.',
      ),
      findsOneWidget,
    );
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
  });

  testWidgets('C4: an automatic account', (tester) async {
    await _pump(tester, 'acc-youtube');

    expect(find.text('Lyes makes'), findsOneWidget);
    expect(find.text('Channel'), findsOneWidget);
    _expectRows({
      'Mode': 'Automatic',
      'Sign-in expires': 'in 120 days',
      'Delete from pushIt': 'Automatic',
      'Statistics': 'Available',
    });
    expect(find.textContaining('approves pushIt'), findsNothing);
  });

  testWidgets('C4: a signed-out account reconnects through C5', (tester) async {
    await _pump(tester, 'acc-tiktok');
    _expectRows({'Health': 'Session expired', 'Sign-in expires': 'Expired'});

    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect TikTok'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reconnect'));
    await tester.pumpAndSettle();

    _expectRows({'Health': 'Connected', 'Sign-in expires': 'in 60 days'});
  });

  testWidgets('disconnects after asking, then leaves', (tester) async {
    final router = await _pump(tester, 'acc-youtube');

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Disconnect YouTube?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tester.pumpAndSettle();

    verify(router.pop).called(1);
  });

  testWidgets('keeps the account when the user changes their mind', (
    tester,
  ) async {
    final router = await _pump(tester, 'acc-youtube');

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();

    verifyNever(router.pop);
    expect(find.text('Lyes makes'), findsOneWidget);
  });

  testAcrossLayouts('C4: an account that is gone', (tester, layout) async {
    await _pump(tester, 'nope', layout: layout);

    expect(find.text('This account is no longer connected.'), findsOneWidget);
  });

  testAcrossLayouts('I3: the error state', (tester, layout) async {
    await _pump(
      tester,
      'acc-youtube',
      dependencies: testDependencies(scenario: Scenario.error),
      layout: layout,
    );

    expect(find.byType(ErrorStateView), findsOneWidget);
  });
}
