// Phase 3 QA: every Agent A screen (A1–A8, B1–B3, C1–C6, H1–H7) through
// the real app (router, shell, fakes), under every scenario, at 360 and
// 412 dp, light and dark, text scale 1.0 and 1.3. Any exception or layout
// overflow fails the sweep. Below it: the I1–I3 states in their scenario,
// and the tap that opens each overlay.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/placeholder_page.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fixtures/fixture_accounts.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/accounts.dart';
import 'package:pushit/features/accounts/presentation/widgets/connect_mode_sheet.dart';
import 'package:pushit/features/accounts/presentation/widgets/x_paid_sheet.dart';
import 'package:pushit/features/plans/plans.dart';

import '../helpers/helpers.dart';

/// A5, A6 and A8: reachable only while signed out.
const List<String> _signedOutRoutes = [
  RoutePaths.signIn,
  RoutePaths.register,
  RoutePaths.resetPassword,
];

/// B1–B3, C1, C2, C4 and H1–H6, plus Appearance and the Developer menu.
final List<String> _signedInRoutes = [
  RoutePaths.home,
  RoutePaths.activity,
  RoutePaths.accounts,
  RoutePaths.addAccount,
  RoutePaths.accountDetailFor(FixtureIds.youtubeAccount),
  RoutePaths.settings,
  RoutePaths.plans,
  RoutePaths.notificationSettings,
  RoutePaths.invite,
  RoutePaths.feedback,
  RoutePaths.appearance,
  RoutePaths.developer,
];

/// The pages on a list load, which the `error` scenario fails (I3).
final List<String> _listRoutes = [
  RoutePaths.home,
  RoutePaths.activity,
  RoutePaths.accounts,
  RoutePaths.accountDetailFor(FixtureIds.youtubeAccount),
];

/// Every page that waits for data, so shows I2 in the `slow` scenario.
final List<String> _loadingRoutes = [
  ..._listRoutes,
  RoutePaths.plans,
  RoutePaths.notificationSettings,
  RoutePaths.invite,
];

/// The four tab roots, under the shell's offline banner (I1).
const List<String> _tabRoutes = [
  RoutePaths.home,
  RoutePaths.calendar,
  RoutePaths.library,
  RoutePaths.accounts,
];

/// I1's text, from `commonOfflineBanner`.
const String _offlineBanner = 'No connection. Scheduled posts still go out.';

const AppAccess _signedOut = AppAccess(isOnboarded: true, isSignedIn: false);
const AppAccess _signedIn = AppAccess(isOnboarded: true, isSignedIn: true);

/// The real app on [dependencies], with [access] driving the router.
Future<GoRouter> _pumpApp(
  WidgetTester tester, {
  required Dependencies dependencies,
  required ValueNotifier<AppAccess> access,
  ThemeMode mode = ThemeMode.light,
}) async {
  final router = buildAppRouter(access: access);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    PushItApp(
      dependencies: dependencies,
      preferences: InMemoryAppPreferences(themeMode: mode),
      router: router,
    ),
  );
  return router;
}

/// Goes to [route] and checks it landed there as a real screen, cleanly.
Future<void> _visit(
  WidgetTester tester,
  GoRouter router,
  String route,
  String name,
) async {
  router.go(route);
  await tester.pumpAndSettle();
  _expectClean(tester, router, route, name);
}

void _expectClean(
  WidgetTester tester,
  GoRouter router,
  String route,
  String name,
) {
  expect(tester.takeException(), isNull, reason: '$route under $name');
  expect(router.state.uri.path, route, reason: 'landed on $route ($name)');
  expect(
    find.byType(PlaceholderPage),
    findsNothing,
    reason: '$route is a real screen',
  );
}

/// Opens an overlay over the current page, checks it, then closes it.
Future<void> _overlay(
  WidgetTester tester,
  GoRouter router,
  String label,
  String name,
  Future<Object?> Function(BuildContext context) open,
) async {
  final navigator = router.routerDelegate.navigatorKey.currentState!;
  unawaited(open(navigator.context));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: '$label under $name');
  navigator.pop();
  await tester.pumpAndSettle();
}

void main() {
  for (final scenario in Scenario.values) {
    for (final size in const [Size(360, 800), Size(412, 915)]) {
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final scale in const [1.0, 1.3]) {
          final name =
              '${scenario.name} ${size.width.toInt()} ${mode.name} x$scale';
          testWidgets('QA sweep A: $name', (tester) async {
            tester.view
              ..physicalSize = size
              ..devicePixelRatio = 1;
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            final dependencies = testDependencies(scenario: scenario);
            final access = ValueNotifier(
              const AppAccess.unknown(isOnboarded: false),
            );
            addTearDown(access.dispose);
            final router = await _pumpApp(
              tester,
              dependencies: dependencies,
              access: access,
              mode: mode,
            );
            await tester.pumpAndSettle();

            // A1, while the sign-in state loads.
            _expectClean(tester, router, RoutePaths.splash, name);

            // A2–A4: the splash leads to the pager on a fresh install.
            access.value = const AppAccess(
              isOnboarded: false,
              isSignedIn: false,
            );
            await tester.pumpAndSettle();
            _expectClean(tester, router, RoutePaths.onboarding, name);
            for (var page = 1; page < 3; page++) {
              await tester.tap(find.text('Next'));
              await tester.pumpAndSettle();
              _expectClean(tester, router, RoutePaths.onboarding, name);
            }
            expect(find.text('Connect an account'), findsOneWidget);

            access.value = _signedOut;
            for (final route in _signedOutRoutes) {
              await _visit(tester, router, route, name);
            }

            // A7: signed in, email not verified yet.
            await dependencies.auth.register(
              name: 'Lyes',
              email: 'lyes@example.com',
              password: 'password',
            );
            access.value = const AppAccess(
              isOnboarded: true,
              isSignedIn: true,
              isEmailVerified: false,
            );
            await _visit(tester, router, RoutePaths.verifyEmail, name);

            await dependencies.auth.signInWithGoogle();
            access.value = _signedIn;
            for (final route in _signedInRoutes) {
              await _visit(tester, router, route, name);
            }

            // C3, C5, C6 and H3, over C2.
            await _visit(tester, router, RoutePaths.addAccount, name);
            await _overlay(
              tester,
              router,
              'C3',
              name,
              (context) => showConnectModeSheet(
                context: context,
                platform: PlatformId.threads,
              ),
            );
            await _overlay(
              tester,
              router,
              'C5',
              name,
              (context) => showReconnectDialog(
                context: context,
                account: fixtureAccounts(testNow).last,
                risk: const ReconnectRisk(postCount: 2),
              ),
            );
            await _overlay(
              tester,
              router,
              'C6',
              name,
              (context) => showXPaidSheet(context: context),
            );
            await _overlay(
              tester,
              router,
              'H3',
              name,
              (context) => showLimitReachedSheet(
                context: context,
                plan: freePlan,
                usage: Usage(
                  postsThisMonth: 10,
                  connectedAccounts: 3,
                  resetsOn: DateTime(2026, 12),
                ),
              ),
            );

            // H7, from its row on H1.
            await _visit(tester, router, RoutePaths.settings, name);
            await tester.scrollUntilVisible(
              find.text('Delete account'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Delete account'));
            await tester.pumpAndSettle();
            expect(find.text('Delete your account?'), findsOneWidget);
            expect(tester.takeException(), isNull, reason: 'H7 under $name');
            await tester.tap(find.text('Keep account'));
            await tester.pumpAndSettle();
            _expectClean(tester, router, RoutePaths.settings, name);
          });
        }
      }
    }
  }

  group('I1–I3 in their scenario', () {
    Future<GoRouter> pumpSignedIn(
      WidgetTester tester,
      Dependencies dependencies,
    ) async {
      final access = ValueNotifier(_signedIn);
      addTearDown(access.dispose);
      return await _pumpApp(tester, dependencies: dependencies, access: access);
    }

    for (final route in _tabRoutes) {
      testWidgets('I1: the shell shows the offline banner on $route', (
        tester,
      ) async {
        final router = await pumpSignedIn(
          tester,
          testDependencies(scenario: Scenario.offline),
        );
        await _visit(tester, router, route, 'offline');

        expect(find.text(_offlineBanner), findsOneWidget);
      });
    }

    testWidgets('I1: no offline banner while online', (tester) async {
      final router = await pumpSignedIn(tester, testDependencies());
      await _visit(tester, router, RoutePaths.home, 'populated');

      expect(find.text(_offlineBanner), findsNothing);
    });

    for (final route in _loadingRoutes) {
      testWidgets('I2: $route shows the skeleton until the data loads', (
        tester,
      ) async {
        final router = await pumpSignedIn(
          tester,
          Dependencies.fake(
            scenario: Scenario.slow,
            clock: FixedClock(testNow),
          ),
        );
        router.go(route);
        await tester.pump();
        await tester.pump();

        expect(find.byType(SkeletonList), findsWidgets, reason: route);

        // Pages built under the route (H1 under /settings/…) load too.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(seconds: 2));
        }
        await tester.pumpAndSettle();
        expect(find.byType(SkeletonList), findsNothing, reason: route);
        expect(tester.takeException(), isNull);
      });
    }

    for (final route in _listRoutes) {
      testWidgets('I3: $route shows the error state on error', (tester) async {
        final router = await pumpSignedIn(
          tester,
          testDependencies(scenario: Scenario.error),
        );
        await _visit(tester, router, route, 'error');

        expect(find.byType(ErrorStateView), findsWidgets, reason: route);
      });
    }
  });

  group('each overlay opens from its real trigger', () {
    Future<GoRouter> pumpAt(
      WidgetTester tester,
      String route, {
      Scenario scenario = Scenario.populated,
    }) async {
      final dependencies = testDependencies(scenario: scenario);
      await dependencies.auth.signInWithGoogle();
      final access = ValueNotifier(_signedIn);
      addTearDown(access.dispose);
      final router = await _pumpApp(
        tester,
        dependencies: dependencies,
        access: access,
      );
      await _visit(tester, router, route, scenario.name);
      return router;
    }

    testWidgets('C3: an unconnected platform on C2', (tester) async {
      await pumpAt(tester, RoutePaths.addAccount);
      await tester.ensureVisible(find.text('Threads'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Threads'));
      await tester.pumpAndSettle();

      expect(find.text('Connect Threads'), findsOneWidget);
    });

    testWidgets('C6: X on C2, on the Free plan', (tester) async {
      await pumpAt(tester, RoutePaths.addAccount, scenario: Scenario.freeLimit);
      await tester.ensureVisible(find.text('X'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('X'));
      await tester.pumpAndSettle();

      expect(find.text('X is on paid plans'), findsOneWidget);
    });

    testWidgets('C5: Reconnect on C1', (tester) async {
      await pumpAt(tester, RoutePaths.accounts);
      await tester.tap(find.text('Reconnect').first);
      await tester.pumpAndSettle();

      expect(find.text('Reconnect TikTok'), findsOneWidget);
    });
  });
}
