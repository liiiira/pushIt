import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/widgets/app_time_wheel.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/scenario.dart';

import '../../helpers/helpers.dart';

const _signedIn = AppAccess(isOnboarded: true, isSignedIn: true);

/// Opens the composer, uploads the first gallery video and names it for
/// YouTube (D4).
Future<GoRouter> _toPost(
  WidgetTester tester, {
  Scenario scenario = Scenario.populated,
  Dependencies? dependencies,
}) async {
  final router = buildAppRouter(access: ValueNotifier(_signedIn));
  addTearDown(router.dispose);
  await tester.pumpWidget(
    PushItApp(
      dependencies: dependencies ?? testDependencies(scenario: scenario),
      preferences: InMemoryAppPreferences(),
      router: router,
    ),
  );
  await tester.pumpAndSettle();
  router.go(RoutePaths.compose);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose a video'));
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('composer-title')), 'Studio');
  await tester.pumpAndSettle();
  return router;
}

/// [_toPost], then D8.
Future<GoRouter> _toCheck(
  WidgetTester tester, {
  Scenario scenario = Scenario.populated,
  Dependencies? dependencies,
}) async {
  final router = await _toPost(
    tester,
    scenario: scenario,
    dependencies: dependencies,
  );
  await tester.tap(find.text('Schedule'));
  await tester.pumpAndSettle();
  return router;
}

/// The drafts in [dependencies], by title. The fakes answer on a timer, so
/// this reads them outside the test's fake clock.
Future<List<String>> _drafts(
  WidgetTester tester,
  Dependencies dependencies,
) async {
  final posts = await tester.runAsync(
    () => dependencies.posts.watchPosts().first,
  );
  return [
    for (final post in posts!)
      if (post.isDraft) post.givenTitle,
  ];
}

/// Android's back button, as many times as it takes to leave the composer.
Future<void> _backOutOfComposer(WidgetTester tester, GoRouter router) async {
  for (var i = 0; i < 5; i++) {
    if (!_inComposer(router)) return;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }
}

bool _inComposer(GoRouter router) => router
    .routerDelegate
    .currentConfiguration
    .uri
    .path
    .startsWith(RoutePaths.compose);

void main() {
  testWidgets('D8 → D9 → D13: schedule on the ready platforms', (tester) async {
    await _toCheck(tester);

    // Studio tour (1:42) defaults to YouTube, Instagram and TikTok; TikTok's
    // session expired and has no privacy yet.
    expect(find.text('Check'), findsOneWidget);
    expect(find.text('Ready'), findsNWidgets(2));
    expect(find.text('Sign in again to post'), findsOneWidget);
    expect(find.text('2 problems to fix before scheduling.'), findsOneWidget);

    await tester.tap(find.text('Continue with 2 platforms'));
    await tester.pumpAndSettle();
    expect(find.text('When'), findsOneWidget);
    final wheel = tester.widget<AppTimeWheel>(find.byType(AppTimeWheel));
    expect((wheel.hour, wheel.minute), (17, 0));

    await tester.tap(find.text('Set time'));
    await tester.pumpAndSettle();
    expect(find.text('Scheduled'), findsOneWidget);
    expect(
      find.text(
        'Thu 12 Nov at 17:00 on YouTube. Instagram is assisted, so we '
        'will remind you at 17:00.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('View in calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Scheduled'), findsNothing);
  });

  testWidgets('the D8 fixes: reconnect, then choose privacy', (tester) async {
    await _toCheck(tester);
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect TikTok'), findsOneWidget);
    await tester.tap(find.text('Reconnect').last);
    await tester.pumpAndSettle();
    expect(find.text('1 problem to fix before scheduling.'), findsOneWidget);

    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Everyone'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to schedule.'), findsOneWidget);
    expect(find.text('Continue with 3 platforms'), findsOneWidget);
  });

  testWidgets('freeLimit: scheduling opens the limit sheet (H3)', (
    tester,
  ) async {
    await _toCheck(tester, scenario: Scenario.freeLimit);
    await tester.tap(find.textContaining('Continue with'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set time'));
    await tester.pumpAndSettle();
    expect(find.text('Save as draft'), findsOneWidget);
  });

  testWidgets('dismissing When keeps every platform selected', (tester) async {
    // A phone's height, so the scrim shows above the sheet.
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _toCheck(tester);
    await tester.tap(find.text('Continue with 2 platforms'));
    await tester.pumpAndSettle();
    expect(find.text('When'), findsOneWidget);

    // Dismiss the sheet by tapping the scrim above it.
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    expect(find.text('When'), findsNothing);
    expect(find.text('2 problems to fix before scheduling.'), findsOneWidget);
    expect(find.text('Sign in again to post'), findsOneWidget);
  });

  testWidgets('Android back on D13 leaves the composer and keeps no draft', (
    tester,
  ) async {
    final dependencies = testDependencies();
    final router = await _toCheck(tester, dependencies: dependencies);
    final draftsBefore = await _drafts(tester, dependencies);
    await tester.tap(find.text('Continue with 2 platforms'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set time'));
    await tester.pumpAndSettle();
    expect(find.text('Scheduled'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_inComposer(router), isFalse);
    // Nothing left to close and save: the old path went back to D1, whose ×
    // saved the scheduled post as a draft too.
    await _backOutOfComposer(tester, router);
    expect(await _drafts(tester, dependencies), draftsBefore);
    expect(find.text('Saved to drafts'), findsNothing);
  });

  testWidgets('Android back out of the composer saves a draft, as × does', (
    tester,
  ) async {
    final dependencies = testDependencies();
    final router = await _toPost(tester, dependencies: dependencies);
    final draftsBefore = await _drafts(tester, dependencies);
    expect(draftsBefore, isNot(contains('Studio')));

    await _backOutOfComposer(tester, router);
    expect(_inComposer(router), isFalse);
    expect(await _drafts(tester, dependencies), ['Studio', ...draftsBefore]);
    expect(find.text('Saved to drafts'), findsOneWidget);
  });
}
