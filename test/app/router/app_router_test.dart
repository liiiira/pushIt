import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/open_from_outside.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/app/router/tab_transitions.dart';
import 'package:pushit/core/design_system/widgets/app_bottom_nav.dart';
import 'package:pushit/core/design_system/widgets/offline_banner.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';
import 'package:pushit/features/assisted/presentation/pages/assisted_page.dart';
import 'package:pushit/features/composer/presentation/views/captions_view.dart';
import 'package:pushit/features/dev/presentation/pages/components_page.dart';

import '../../helpers/helpers.dart';

const _launching = AppAccess.unknown(isOnboarded: true);
const _newUser = AppAccess(isOnboarded: false, isSignedIn: false);
const _signedOut = AppAccess(isOnboarded: true, isSignedIn: false);
const _signedIn = AppAccess(isOnboarded: true, isSignedIn: true);
const _unverified = AppAccess(
  isOnboarded: true,
  isSignedIn: true,
  isEmailVerified: false,
);

/// Offline until the test calls [goOnline].
final class _Connectivity implements ConnectivityRepository {
  final _changes = StreamController<bool>.broadcast();
  var _isOnline = false;

  void goOnline() {
    _isOnline = true;
    _changes.add(true);
  }

  @override
  Stream<bool> watchOnline() => Stream.multi((controller) {
    controller.add(_isOnline);
    final subscription = _changes.stream.listen(controller.add);
    controller.onCancel = subscription.cancel;
  });
}

/// [dependencies] with [connectivity] in place of the fake one.
Dependencies _withConnectivity(
  Dependencies dependencies,
  ConnectivityRepository connectivity,
) => Dependencies(
  clock: dependencies.clock,
  auth: dependencies.auth,
  accounts: dependencies.accounts,
  media: dependencies.media,
  posts: dependencies.posts,
  captionSuggestions: dependencies.captionSuggestions,
  activity: dependencies.activity,
  subscription: dependencies.subscription,
  notificationSettings: dependencies.notificationSettings,
  referral: dependencies.referral,
  feedback: dependencies.feedback,
  connectivity: connectivity,
  pushTokens: dependencies.pushTokens,
  assistedVideos: dependencies.assistedVideos,
  scenario: dependencies.scenario,
);

/// Checks that the router shows [screenId] at [path].
void _expectAt(GoRouter router, String path, String screenId) {
  expect(router.state.uri.path, path, reason: screenId);
}

Future<GoRouter> _pumpRouter(
  WidgetTester tester, {
  required ValueListenable<AppAccess> access,
  Scenario scenario = Scenario.populated,
  Dependencies? dependencies,
}) async {
  final router = buildAppRouter(access: access);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    PushItApp(
      dependencies: dependencies ?? testDependencies(scenario: scenario),
      preferences: InMemoryAppPreferences(),
      router: router,
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// Goes to [location] and expects [screenId] there, or at [redirectedTo].
Future<void> _expectScreen(
  WidgetTester tester,
  GoRouter router,
  String location,
  String screenId, {
  String? redirectedTo,
}) async {
  router.go(location);
  await tester.pumpAndSettle();
  _expectAt(router, redirectedTo ?? location, screenId);
}

void main() {
  testWidgets('starts on the splash', (tester) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_launching));

    _expectAt(router, RoutePaths.splash, 'A1');
  });

  testWidgets('leaves the splash once the sign-in state is known', (
    tester,
  ) async {
    final access = ValueNotifier(_launching);
    addTearDown(access.dispose);
    final router = await _pumpRouter(tester, access: access);

    access.value = _signedIn;
    await tester.pumpAndSettle();

    _expectAt(router, RoutePaths.home, 'B1');
  });

  testWidgets('serves the onboarding to a new user', (tester) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_newUser));

    await _expectScreen(tester, router, RoutePaths.onboarding, 'A2');
  });

  testWidgets('serves the signed-out auth screens when signed out', (
    tester,
  ) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_signedOut));

    await _expectScreen(tester, router, RoutePaths.signIn, 'A5');
    await _expectScreen(tester, router, RoutePaths.register, 'A6');
    await _expectScreen(tester, router, RoutePaths.resetPassword, 'A8');
  });

  testWidgets('serves every app screen when signed in', (tester) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_signedIn));
    final screens = <String, String>{
      RoutePaths.home: 'B1',
      RoutePaths.activity: 'B3',
      RoutePaths.accounts: 'C1',
      RoutePaths.addAccount: 'C2',
      RoutePaths.accountDetailFor('a1'): 'C4',
      RoutePaths.compose: 'D1',
      RoutePaths.composeUpload: 'D2',
      RoutePaths.composePost: 'D4',
      RoutePaths.composePostCaptions: 'D5',
      RoutePaths.composePostCover: 'D6',
      RoutePaths.composePostTikTok: 'D7',
      RoutePaths.composePostCheck: 'D8',
      RoutePaths.composeDrafts: 'D12',
      RoutePaths.composeScheduled: 'D13',
      RoutePaths.calendar: 'E1',
      RoutePaths.library: 'F1',
      RoutePaths.libraryPostFor('p1'): 'F3',
      RoutePaths.libraryPostEditFor('p1'): 'F5',
      RoutePaths.libraryPostDeleteFor('p1'): 'F6',
      RoutePaths.libraryPostDeleteResultFor('p1'): 'F7',
      RoutePaths.assistedFor('p1', 'tiktok'): 'G2',
      RoutePaths.assistedDeleteFor('p1', 'tiktok'): 'G3',
      RoutePaths.settings: 'H1',
      RoutePaths.plans: 'H2',
      RoutePaths.notificationSettings: 'H4',
      RoutePaths.invite: 'H5',
      RoutePaths.feedback: 'H6',
      RoutePaths.appearance: 'appearance',
      RoutePaths.developer: 'developer',
    };

    for (final MapEntry(key: location, value: screenId) in screens.entries) {
      await _expectScreen(tester, router, location, screenId);
    }

    router.go(RoutePaths.devComponents);
    await tester.pumpAndSettle();
    expect(find.byType(ComponentsPage), findsOneWidget);
  });

  testWidgets('G2 opened by a push knows it came from a reminder', (
    tester,
  ) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_signedIn));
    // As PushCoordinator opens it: by location only, pushed.
    openFromOutside(
      router,
      RoutePaths.assistedFor('p1', 'tiktok', fromReminder: true),
    );
    await tester.pumpAndSettle();

    final page = tester.widget<AssistedPage>(find.byType(AssistedPage));
    expect(page.entry.isFromReminder, isTrue);
    expect(page.postId, 'p1');
  });

  testWidgets('D5 opens on the platform its address names', (tester) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_signedIn));
    router.go(RoutePaths.composePostCaptionsFor('bluesky'));
    await tester.pumpAndSettle();

    final view = tester.widget<CaptionsView>(find.byType(CaptionsView));
    expect(view.initial, PlatformId.bluesky);
  });

  testWidgets('the tabs fade through each other, and keep their place', (
    tester,
  ) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_signedIn));
    router.go(RoutePaths.home);
    await tester.pumpAndSettle();

    expect(find.byType(FadeThroughBranches), findsOneWidget);
    router.go(RoutePaths.library);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byType(FadeTransition, skipOffstage: false).evaluate().where((
        element,
      ) {
        final opacity = (element.widget as FadeTransition).opacity.value;
        return opacity > 0 && opacity < 1;
      }),
      isNotEmpty,
    );
    await tester.pumpAndSettle();
    _expectAt(router, RoutePaths.library, 'F1');
  });

  testWidgets('serves verify email while the email is not verified', (
    tester,
  ) async {
    final router = await _pumpRouter(
      tester,
      access: ValueNotifier(_unverified),
    );

    await _expectScreen(tester, router, RoutePaths.verifyEmail, 'A7');
  });

  testWidgets('leaves verify email for home once the email is verified', (
    tester,
  ) async {
    final access = ValueNotifier(_unverified);
    final router = await _pumpRouter(tester, access: access);
    router.go(RoutePaths.verifyEmail);
    await tester.pumpAndSettle();

    access.value = _signedIn;
    await tester.pumpAndSettle();

    expect(router.state.uri.path, RoutePaths.home);
  });

  testWidgets('applies the redirects', (tester) async {
    final router = await _pumpRouter(tester, access: ValueNotifier(_signedOut));

    await _expectScreen(
      tester,
      router,
      RoutePaths.root,
      'A5',
      redirectedTo: RoutePaths.signIn,
    );
    await _expectScreen(
      tester,
      router,
      RoutePaths.libraryPostFor('p1'),
      'A5',
      redirectedTo: RoutePaths.signIn,
    );
  });

  testWidgets('follows access changes', (tester) async {
    final access = ValueNotifier(_signedOut);
    addTearDown(access.dispose);
    final router = await _pumpRouter(tester, access: access);
    await _expectScreen(tester, router, RoutePaths.signIn, 'A5');

    access.value = _signedIn;
    await tester.pumpAndSettle();

    _expectAt(router, RoutePaths.home, 'B1');
  });

  group('a navigation the access rules block', () {
    const entry = AssistedEntry(isCaptionCopied: true);
    final g2 = RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram');

    ValueNotifier<AppAccess> accessFrom(AppAccess start) {
      final access = ValueNotifier(start);
      addTearDown(access.dispose);
      return access;
    }

    /// G2 is on top with its `extra`, and closing it leads home.
    Future<void> expectG2OverHome(WidgetTester tester, GoRouter router) async {
      expect(router.state.uri.path, g2);
      expect(router.state.extra, entry);
      router.pop();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.home);
    }

    testWidgets('opens after sign-in with its extra (G1 on a cold start)', (
      tester,
    ) async {
      final access = accessFrom(_signedOut);
      final router = await _pumpRouter(tester, access: access);

      unawaited(router.push<Object?>(g2, extra: entry));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.signIn);

      access.value = _signedIn;
      await tester.pumpAndSettle();

      await expectG2OverHome(tester, router);
    });

    testWidgets('opens after the splash and sign-in', (tester) async {
      final access = accessFrom(_launching);
      final router = await _pumpRouter(tester, access: access);

      unawaited(router.push<Object?>(g2, extra: entry));
      await tester.pumpAndSettle();
      access.value = _signedOut;
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.signIn);

      access.value = _signedIn;
      await tester.pumpAndSettle();

      await expectG2OverHome(tester, router);
    });

    testWidgets('opens once a signed-in launch leaves the splash', (
      tester,
    ) async {
      final access = accessFrom(_launching);
      final router = await _pumpRouter(tester, access: access);

      unawaited(router.push<Object?>(g2, extra: entry));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.splash);

      access.value = _signedIn;
      await tester.pumpAndSettle();

      await expectG2OverHome(tester, router);
    });

    // Push notifications (slice A6) will open these on a cold start.
    for (final (tab, index) in [
      (RoutePaths.calendar, 1),
      (RoutePaths.library, 2),
      (RoutePaths.accounts, 3),
    ]) {
      testWidgets('a tab opens as that tab, highlighted: $tab', (tester) async {
        final access = accessFrom(_signedOut);
        final router = await _pumpRouter(tester, access: access);

        unawaited(router.push<void>(tab));
        await tester.pumpAndSettle();
        access.value = _signedIn;
        await tester.pumpAndSettle();

        expect(router.state.uri.path, tab);
        expect(
          tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
          index,
        );
      });
    }

    testWidgets("another tab's screen opens over Home, as from Home", (
      tester,
    ) async {
      final access = accessFrom(_signedOut);
      final router = await _pumpRouter(tester, access: access);
      final post = RoutePaths.libraryPostFor(FixtureIds.behindTheDesk);

      unawaited(router.push<void>(post));
      await tester.pumpAndSettle();
      access.value = _signedIn;
      await tester.pumpAndSettle();

      expect(router.state.uri.path, post);
      router.pop();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.home);
      expect(
        tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
        0,
      );
    });

    testWidgets('is not the screen the user signed out from', (tester) async {
      final access = accessFrom(_signedIn);
      final router = await _pumpRouter(tester, access: access);
      unawaited(router.push<Object?>(RoutePaths.settings));
      await tester.pumpAndSettle();
      unawaited(router.push<Object?>(RoutePaths.notificationSettings));
      await tester.pumpAndSettle();

      access.value = _signedOut;
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.signIn);
      access.value = _signedIn;
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.home);
      expect(router.canPop(), isFalse);
    });

    testWidgets('is never an entry screen', (tester) async {
      final access = accessFrom(_signedIn);
      final router = await _pumpRouter(tester, access: access);
      router.go(RoutePaths.signIn);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.home);

      access.value = _signedOut;
      await tester.pumpAndSettle();
      access.value = _signedIn;
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.home);
      expect(router.canPop(), isFalse);
    });
  });

  group('opening from outside, signed in (a push tap)', () {
    Future<GoRouter> atHome(WidgetTester tester) async {
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
      );
      router.go(RoutePaths.home);
      await tester.pumpAndSettle();
      return router;
    }

    int highlighted(WidgetTester tester) =>
        tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex;

    testWidgets('a tab opens as that tab', (tester) async {
      final router = await atHome(tester);

      openFromOutside(router, RoutePaths.accounts);
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.accounts);
      expect(highlighted(tester), 3);
    });

    testWidgets('a screen opens over the current one, and closes back', (
      tester,
    ) async {
      final router = await atHome(tester);
      final post = RoutePaths.libraryPostFor(FixtureIds.behindTheDesk);

      openFromOutside(router, post);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, post);

      router.pop();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.home);
      expect(highlighted(tester), 0);
    });
  });

  group('shell', () {
    testWidgets('shows the bottom nav on the four tabs only', (tester) async {
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
      );

      for (final tab in [
        RoutePaths.home,
        RoutePaths.calendar,
        RoutePaths.library,
        RoutePaths.accounts,
      ]) {
        router.go(tab);
        await tester.pumpAndSettle();
        expect(find.byType(AppBottomNav), findsOneWidget, reason: tab);
      }

      for (final fullScreen in [
        RoutePaths.activity,
        RoutePaths.addAccount,
        RoutePaths.libraryPostFor('p1'),
        RoutePaths.compose,
        RoutePaths.settings,
      ]) {
        router.go(fullScreen);
        await tester.pumpAndSettle();
        expect(find.byType(AppBottomNav), findsNothing, reason: fullScreen);
      }
    });

    testWidgets('switches tabs from the bottom nav', (tester) async {
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
      );
      router.go(RoutePaths.home);
      await tester.pumpAndSettle();
      final l10n = lookupAppLocalizations(const Locale('en'));

      await tester.tap(find.text(l10n.commonNavLibrary));
      await tester.pumpAndSettle();
      _expectAt(router, RoutePaths.library, 'F1');

      await tester.tap(find.text(l10n.commonNavCalendar));
      await tester.pumpAndSettle();
      _expectAt(router, RoutePaths.calendar, 'E1');

      await tester.tap(find.text(l10n.commonNavAccounts));
      await tester.pumpAndSettle();
      _expectAt(router, RoutePaths.accounts, 'C1');

      await tester.tap(find.text(l10n.commonNavHome));
      await tester.pumpAndSettle();
      _expectAt(router, RoutePaths.home, 'B1');
    });

    testWidgets('opens the composer full screen from the create button', (
      tester,
    ) async {
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
      );
      router.go(RoutePaths.library);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(AppBottomNav.createKey));
      await tester.pumpAndSettle();

      _expectAt(router, RoutePaths.compose, 'D1');
      expect(find.byType(AppBottomNav), findsNothing);

      router.pop();
      await tester.pumpAndSettle();
      _expectAt(router, RoutePaths.library, 'F1');
      expect(find.byType(AppBottomNav), findsOneWidget);
    });

    testWidgets("opens another tab's screens from Home and comes back", (
      tester,
    ) async {
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
      );
      router.go(RoutePaths.home);
      await tester.pumpAndSettle();

      for (final location in [
        RoutePaths.libraryPostFor('p1'),
        RoutePaths.addAccount,
        RoutePaths.activity,
        RoutePaths.settings,
      ]) {
        unawaited(router.push<void>(location));
        await tester.pumpAndSettle();
        expect(router.state.uri.path, location);

        router.pop();
        await tester.pumpAndSettle();
        expect(router.state.uri.path, RoutePaths.home, reason: location);
        expect(
          tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
          0,
          reason: location,
        );
      }
    });

    testWidgets('shows the offline banner on the tabs while offline', (
      tester,
    ) async {
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
        scenario: Scenario.offline,
      );
      router.go(RoutePaths.home);
      await tester.pumpAndSettle();

      expect(find.byType(OfflineBanner), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(OfflineBanner)).dy,
        lessThan(tester.getTopLeft(find.byType(StatefulNavigationShell)).dy),
      );
      expect(
        tester.getRect(find.byType(StatefulNavigationShell)).bottom,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(AppBottomNav)).dy),
      );
    });

    testWidgets('keeps the tabs when the connection comes back', (
      tester,
    ) async {
      final connectivity = _Connectivity();
      final dependencies = _withConnectivity(
        testDependencies(scenario: Scenario.offline),
        connectivity,
      );
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
        dependencies: dependencies,
      );
      router.go(RoutePaths.library);
      await tester.pumpAndSettle();
      final tabs = tester.state(find.byType(StatefulNavigationShell));
      expect(find.byType(OfflineBanner), findsOneWidget);

      connectivity.goOnline();
      await tester.pumpAndSettle();

      expect(find.byType(OfflineBanner), findsNothing);
      expect(tester.state(find.byType(StatefulNavigationShell)), same(tabs));
      _expectAt(router, RoutePaths.library, 'F1');
    });

    testWidgets('shows no offline banner while online', (tester) async {
      final router = await _pumpRouter(
        tester,
        access: ValueNotifier(_signedIn),
      );
      router.go(RoutePaths.home);
      await tester.pumpAndSettle();

      expect(find.byType(OfflineBanner), findsNothing);
    });
  });
}
