import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/pages/add_account_page.dart';

import '../../../../helpers/helpers.dart';

Future<MockGoRouter> _pump(
  WidgetTester tester,
  Dependencies dependencies, {
  TestLayout? layout,
}) async {
  final router = MockGoRouter();
  when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
  when(router.canPop).thenReturn(true);
  await tester.pumpApp(
    const AddAccountPage(),
    layout: layout,
    router: router,
    repositories: repositoryProvidersOf(dependencies),
  );
  await tester.pump();
  return router;
}

/// The C2 row of [platform].
Finder _row(String platform) =>
    find.ancestor(of: find.text(platform), matching: find.byType(AppListRow));

const _platforms = {
  'YouTube': 'Channel',
  'Instagram': 'Professional or personal account',
  'Facebook': 'Page',
  'Threads': 'Profile',
  'LinkedIn': 'Personal profile',
};

void main() {
  testAcrossLayouts('C2: every platform and what it connects', (
    tester,
    layout,
  ) async {
    await _pump(tester, testDependencies(), layout: layout);

    expect(find.text('Add account'), findsOneWidget);
    for (final MapEntry(key: name, value: kind) in _platforms.entries) {
      expect(find.text(name), findsOneWidget, reason: name);
      expect(find.text(kind), findsOneWidget, reason: kind);
    }
    for (final name in ['TikTok', 'Bluesky', 'X']) {
      await tester.scrollUntilVisible(find.text(name), 100);
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Account'), findsNWidgets(3));
    expect(find.byIcon(LucideIcons.lock), findsNothing);
  });

  testAcrossLayouts('C2: a platform already connected says so', (
    tester,
    layout,
  ) async {
    await _pump(tester, testDependencies(), layout: layout);

    // YouTube, Instagram, Facebook, and TikTok: its sign-in expired, but it
    // is connected, and C4 signs in again.
    await tester.scrollUntilVisible(find.text('TikTok'), 100);
    expect(find.text('Connected'), findsNWidgets(4));
    expect(
      find.descendant(
        of: _row('YouTube'),
        matching: find.byIcon(LucideIcons.chevronRight),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: _row('Threads'),
        matching: find.byIcon(LucideIcons.chevronRight),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a platform already connected does nothing on a tap', (
    tester,
  ) async {
    final router = await _pump(tester, testDependencies());

    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();

    expect(find.text('Connect YouTube'), findsNothing);
    verifyNever(router.pop);
  });

  testAcrossLayouts('C2 on Free: X needs a paid plan', (tester, layout) async {
    await _pump(
      tester,
      testDependencies(scenario: Scenario.freeLimit),
      layout: layout,
    );

    await tester.scrollUntilVisible(find.text('X'), 100);
    expect(find.text('Pro and Studio plans'), findsOneWidget);
    expect(find.byIcon(LucideIcons.lock), findsOneWidget);
  });

  testWidgets('X on Free opens C6, then the plans', (tester) async {
    final router = await _pump(
      tester,
      testDependencies(scenario: Scenario.freeLimit),
    );

    await tester.scrollUntilVisible(find.text('X'), 100);
    await tester.tap(find.text('X'));
    await tester.pumpAndSettle();
    expect(find.text('X is on paid plans'), findsOneWidget);
    await tester.tap(find.text('See plans'));
    await tester.pumpAndSettle();

    verify(() => router.push<Object?>(RoutePaths.plans)).called(1);
  });

  testWidgets('a platform opens C3, connects, and closes', (tester) async {
    final dependencies = testDependencies(scenario: Scenario.firstUse);
    final router = await _pump(tester, dependencies);

    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    expect(find.text('Connect YouTube'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    verify(router.pop).called(1);
    final accounts = await tester.runAsync(
      () => dependencies.accounts.watchAccounts().first,
    );
    expect(accounts?.single.platform, PlatformId.youtube);
  });

  testWidgets('says when the plan holds no more accounts', (tester) async {
    final router = await _pump(
      tester,
      testDependencies(scenario: Scenario.freeLimit),
    );

    await tester.tap(find.text('Threads'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(
      find.text('Your Free plan connects up to 3 accounts.'),
      findsOneWidget,
    );
    verifyNever(router.pop);
    await tester.tap(find.text('See plans'));
    verify(() => router.push<Object?>(RoutePaths.plans)).called(1);
  });
}
