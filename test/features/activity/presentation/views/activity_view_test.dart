import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fake_database.dart';
import 'package:pushit/data/fake/fake_posts_repository.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/activity/presentation/pages/activity_page.dart';
import 'package:pushit/features/activity/presentation/widgets/activity_row.dart';

import '../../../../helpers/helpers.dart';

Future<void> _pump(
  WidgetTester tester,
  Dependencies dependencies, {
  TestLayout? layout,
}) async {
  await tester.pumpApp(
    const ActivityPage(),
    layout: layout,
    repositories: repositoryProvidersOf(dependencies),
  );
  await tester.pump();
}

void main() {
  testAcrossLayouts('B3: grouped by day, with Retry on a failure', (
    tester,
    layout,
  ) async {
    await _pump(tester, testDependencies(), layout: layout);

    expect(find.text('Activity'), findsOneWidget);
    for (final text in [
      'Today',
      'Mic test failed on TikTok',
      'Session expired · 13:31',
      'Morning b-roll published',
      '3 platforms · 09:02',
      'Yesterday',
      'TikTok needs reconnecting',
      'Before your next post · 18:45',
      'Lighting test published',
      '2 platforms · 18:32',
      'Earlier',
      'Desk cable fix published',
      '1 platform · Mon 9 Nov, 12:02',
      'Activity is kept for 30 days.',
    ]) {
      await tester.scrollUntilVisible(find.text(text), 100);
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('rows are 68 apart with a 40 dp badge, as B3 draws them', (
    tester,
  ) async {
    await _pump(tester, testDependencies());

    // Yesterday's two rows: no Retry, one day.
    final rows = find.byType(ActivityRow);
    final first = tester.getTopLeft(rows.at(2)).dy;
    final second = tester.getTopLeft(rows.at(3)).dy;
    expect(second - first, 68);
    expect(
      tester.getSize(
        find.descendant(of: rows.at(1), matching: find.byType(Container)).first,
      ),
      const Size.square(AppSizes.iconBadge),
    );
  });

  testWidgets('an assisted reminder opens Assisted posting (G2)', (
    tester,
  ) async {
    final dependencies = testDependencies();
    await (dependencies.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    final router = MockGoRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
    await tester.pumpApp(
      const ActivityPage(),
      router: router,
      repositories: repositoryProvidersOf(dependencies),
    );
    await tester.pump();

    await tester.tap(find.text('Post Behind the desk on Instagram'));

    verify(
      () => router.push<Object?>(
        RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
      ),
    ).called(1);
  });

  testWidgets('a published or failed event opens its post (F2)', (
    tester,
  ) async {
    final router = MockGoRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
    await tester.pumpApp(
      const ActivityPage(),
      router: router,
      repositories: repositoryProvidersOf(testDependencies()),
    );
    await tester.pump();

    await tester.tap(find.text('Morning b-roll published'));
    await tester.tap(find.text('Mic test failed on TikTok'));

    verify(
      () => router.push<Object?>(
        RoutePaths.libraryPostFor(FixtureIds.morningBroll),
      ),
    ).called(1);
    verify(
      () => router.push<Object?>(RoutePaths.libraryPostFor(FixtureIds.micTest)),
    ).called(1);
  });

  testWidgets('an event without a post stays where it is', (tester) async {
    final router = MockGoRouter();
    await tester.pumpApp(
      const ActivityPage(),
      router: router,
      repositories: repositoryProvidersOf(testDependencies()),
    );
    await tester.pump();

    await tester.tap(find.text('TikTok needs reconnecting'));

    verifyNever(() => router.push<Object?>(any()));
  });

  testWidgets('Retry on an expired session reconnects first, then posts', (
    tester,
  ) async {
    final dependencies = testDependencies();
    await _pump(tester, dependencies);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect TikTok'), findsOneWidget);
    expect(find.text('TikTok signed this account out.'), findsOneWidget);
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();

    expect(find.text('Retry'), findsNothing);
    final accounts = await tester.runAsync(
      () => dependencies.accounts.watchAccounts().first,
    );
    expect(
      accounts!
          .firstWhere((account) => account.platform == PlatformId.tiktok)
          .health,
      AccountHealth.connected,
    );
    expect(find.text('Mic test failed on TikTok'), findsOneWidget);
  });

  testAcrossLayouts('B3 empty: nothing happened yet', (tester, layout) async {
    await _pump(
      tester,
      testDependencies(scenario: Scenario.firstUse),
      layout: layout,
    );

    expect(find.byType(EmptyStateView), findsOneWidget);
    expect(find.text('No activity yet'), findsOneWidget);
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

  testAcrossLayouts('I3: the error state, and retry', (tester, layout) async {
    await _pump(
      tester,
      testDependencies(scenario: Scenario.error),
      layout: layout,
    );

    expect(find.byType(ErrorStateView), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ErrorStateView), findsOneWidget);
  });
}
