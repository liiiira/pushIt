import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fake_database.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/features/accounts/presentation/pages/accounts_page.dart';

import '../../../../helpers/helpers.dart';

const _modesExplained =
    'Automatic: pushIt posts for you. Assisted: pushIt reminds you and '
    'opens the app with the video ready.';

Future<void> _pump(
  WidgetTester tester,
  Dependencies dependencies, {
  TestLayout? layout,
  MockGoRouter? router,
}) async {
  await tester.pumpApp(
    const AccountsPage(),
    layout: layout,
    router: router,
    repositories: repositoryProvidersOf(dependencies),
  );
  await tester.pump();
}

void main() {
  testAcrossLayouts('C1: accounts, mode and health, against the plan', (
    tester,
    layout,
  ) async {
    await _pump(tester, testDependencies(), layout: layout);

    for (final text in [
      'Accounts',
      '4 of 10',
      'YouTube',
      'Lyes makes · Automatic',
      'Instagram',
      '@lyes.makes · Assisted',
      'Facebook',
      'Lyes makes, Page · Automatic',
      'TikTok',
      '@lyes.makes · Session expired',
      'Reconnect',
      'Add account',
      _modesExplained,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byIcon(LucideIcons.check), findsNWidgets(3));
    expect(
      tester.getSemantics(find.text('YouTube')).label,
      contains('Connected'),
    );
  });

  testWidgets('Reconnect asks, then reconnects', (tester) async {
    await _pump(tester, testDependencies());

    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect TikTok'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reconnect').last);
    await tester.pumpAndSettle();

    expect(find.text('@lyes.makes · Session expired'), findsNothing);
    expect(find.text('@lyes.makes · Assisted'), findsNWidgets(2));
  });

  testWidgets('opens an account and adds one', (tester) async {
    final router = MockGoRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
    final dependencies = testDependencies();
    await _pump(tester, dependencies, router: router);

    await tester.tap(find.text('YouTube'));
    verify(
      () => router.push<Object?>(RoutePaths.accountDetailFor('acc-youtube')),
    ).called(1);

    await tester.tap(find.text('Add account'));
    verify(() => router.push<Object?>(RoutePaths.addAccount)).called(1);
  });

  testAcrossLayouts('C1 empty: connect the first account', (
    tester,
    layout,
  ) async {
    await _pump(
      tester,
      testDependencies(scenario: Scenario.firstUse),
      layout: layout,
    );

    expect(find.byType(EmptyStateView), findsOneWidget);
    expect(find.text('No accounts yet'), findsOneWidget);
    expect(find.text('Add account'), findsOneWidget);
  });

  testAcrossLayouts('I2: skeletons while loading', (tester, layout) async {
    await _pump(
      tester,
      Dependencies.fake(scenario: Scenario.slow, clock: FixedClock(testNow)),
      layout: layout,
    );

    expect(find.byType(SkeletonList), findsOneWidget);
    await tester.pump(FakeDatabase.defaultLatencyFor(Scenario.slow));
  });

  testAcrossLayouts('I3: the error state', (tester, layout) async {
    await _pump(
      tester,
      testDependencies(scenario: Scenario.error),
      layout: layout,
    );

    expect(find.byType(ErrorStateView), findsOneWidget);
  });
}
