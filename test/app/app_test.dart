import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_access_notifier.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/tokens/app_colors.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/preferences/app_preferences.dart';
import 'package:pushit/core/theme_mode/theme_mode_cubit.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fake_database.dart';
import 'package:pushit/data/fake/fake_posts_repository.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';
import 'package:pushit/features/onboarding/presentation/pages/splash_page.dart';

import '../helpers/helpers.dart';

/// Records the G1 notifications the app shows.
final class _RecordingNotifications implements ReminderNotifications {
  final List<ReminderNotice> shown = [];

  @override
  Future<void> initialize({
    required ValueChanged<ReminderResponse> onResponse,
  }) async {}

  @override
  Future<void> requestPermission() async {}

  @override
  Future<void> show(ReminderNotice notice) async => shown.add(notice);

  @override
  Future<void> cancel(AssistedReminder reminder) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<ReminderResponse?> launchResponse() async => null;
}

void main() {
  testWidgets('runs the router and names the app', (tester) async {
    final router = buildAppRouter(
      access: ValueNotifier(
        const AppAccess(isOnboarded: false, isSignedIn: false),
      ),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      PushItApp(
        dependencies: testDependencies(),
        preferences: InMemoryAppPreferences(),
        router: router,
      ),
    );
    await tester.pumpAndSettle();

    expect(router.state.uri.path, RoutePaths.onboarding);
    final title = tester.widget<Title>(find.byType(Title));
    expect(title.title, 'pushIt');
  });

  for (final (device, expected) in const [
    (Locale('fr', 'FR'), Locale('fr')),
    (Locale('fr', 'CA'), Locale('fr')),
    (Locale('en', 'GB'), Locale('en')),
    (Locale('de', 'DE'), Locale('en')),
  ]) {
    testWidgets('speaks $expected on a $device phone', (tester) async {
      tester.platformDispatcher.localesTestValue = [device];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final router = buildAppRouter(
        access: ValueNotifier(
          const AppAccess(isOnboarded: false, isSignedIn: false),
        ),
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        PushItApp(
          dependencies: testDependencies(),
          preferences: InMemoryAppPreferences(),
          router: router,
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(expected);
      expect(find.text(l10n.onboardingPage1Title), findsOneWidget);
      expect(find.text(l10n.onboardingNext), findsOneWidget);
    });
  }

  testWidgets('shows the splash until the sign-in state is known', (
    tester,
  ) async {
    final preferences = InMemoryAppPreferences(isOnboarded: true);
    final dependencies = Dependencies.fake(
      scenario: Scenario.slow,
      clock: FixedClock(testNow),
    );
    final access = AppAccessNotifier(
      preferences: preferences,
      auth: dependencies.auth,
    );
    addTearDown(access.dispose);
    final router = buildAppRouter(access: access);
    addTearDown(router.dispose);

    await tester.pumpWidget(
      PushItApp(
        dependencies: dependencies,
        preferences: preferences,
        router: router,
      ),
    );
    await tester.pump();
    expect(find.byType(SplashPage), findsOneWidget);
    expect(router.state.uri.path, RoutePaths.splash);

    await tester.pump(FakeDatabase.defaultLatencyFor(Scenario.slow));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, RoutePaths.signIn);
  });

  testWidgets('a first launch goes from the onboarding to sign-in', (
    tester,
  ) async {
    final preferences = InMemoryAppPreferences();
    final dependencies = testDependencies();
    final access = AppAccessNotifier(
      preferences: preferences,
      auth: dependencies.auth,
    );
    addTearDown(access.dispose);
    final router = buildAppRouter(access: access);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      PushItApp(
        dependencies: dependencies,
        preferences: preferences,
        router: router,
      ),
    );
    await tester.pumpAndSettle();
    expect(router.state.uri.path, RoutePaths.onboarding);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, RoutePaths.signIn);
    expect(preferences.isOnboarded, isTrue);
  });

  group('from sign-in, with the real access', () {
    Future<GoRouter> pumpSignedOut(WidgetTester tester) async {
      final preferences = InMemoryAppPreferences(isOnboarded: true);
      final dependencies = testDependencies();
      final access = AppAccessNotifier(
        preferences: preferences,
        auth: dependencies.auth,
      );
      addTearDown(access.dispose);
      final router = buildAppRouter(access: access);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        PushItApp(
          dependencies: dependencies,
          preferences: preferences,
          router: router,
        ),
      );
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.signIn);
      return router;
    }

    Finder field(String label) => find.descendant(
      of: find
          .ancestor(of: find.text(label), matching: find.byType(Column))
          .first,
      matching: find.byType(TextField),
    );

    testWidgets('signing in opens home', (tester) async {
      final router = await pumpSignedOut(tester);

      await tester.enterText(field('Email'), 'lyes@example.com');
      await tester.enterText(field('Password'), 'secret');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.home);
    });

    testWidgets('Google opens home', (tester) async {
      final router = await pumpSignedOut(tester);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.home);
    });

    testWidgets('creating an account opens verify email', (tester) async {
      final router = await pumpSignedOut(tester);
      await tester.tap(find.text('New here? Create an account'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.register);

      await tester.enterText(field('Name'), 'Lyes B.');
      await tester.enterText(field('Email'), 'lyes@example.com');
      await tester.enterText(field('Password'), 'longenough');
      final terms = find.text('I agree to the terms and privacy policy');
      await tester.ensureVisible(terms);
      await tester.tap(terms);
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.verifyEmail);
      expect(find.textContaining('lyes@example.com'), findsOneWidget);
      // The link was just sent: Send again waits.
      expect(find.textContaining('Send again in'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.signIn);
    });

    testWidgets('home reminds an unverified email; A7 then goes back home', (
      tester,
    ) async {
      final router = await pumpSignedOut(tester);
      await tester.tap(find.text('New here? Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Name'), 'Lyes B.');
      await tester.enterText(field('Email'), 'lyes@example.com');
      await tester.enterText(field('Password'), 'longenough');
      final terms = find.text('I agree to the terms and privacy policy');
      await tester.ensureVisible(terms);
      await tester.tap(terms);
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.verifyEmail);

      // As after a restart: the splash opens home, still unverified.
      router.go(RoutePaths.home);
      await tester.pumpAndSettle();
      expect(find.text('Your email is not verified yet'), findsOneWidget);

      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.verifyEmail);
      expect(find.text('Send again'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.home);
      expect(find.text('Your email is not verified yet'), findsOneWidget);
    });

    testWidgets('reset password opens on top of sign-in and goes back', (
      tester,
    ) async {
      final router = await pumpSignedOut(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.resetPassword);

      await tester.enterText(find.byType(TextField), 'lyes@example.com');
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to sign in'));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, RoutePaths.signIn);
    });
  });

  testWidgets('uses the light and dark app themes', (tester) async {
    final router = buildAppRouter(
      access: ValueNotifier(
        const AppAccess(isOnboarded: false, isSignedIn: false),
      ),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      PushItApp(
        dependencies: testDependencies(),
        preferences: InMemoryAppPreferences(),
        router: router,
      ),
    );

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.extension<AppColors>(), AppColors.light);
    expect(app.darkTheme?.extension<AppColors>(), AppColors.dark);
  });

  testWidgets('exposes every repository and the clock', (tester) async {
    final dependencies = testDependencies();
    final found = <Object>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) {
            found
              ..clear()
              ..addAll([
                context.read<Clock>(),
                context.read<AuthRepository>(),
                context.read<AccountsRepository>(),
                context.read<MediaRepository>(),
                context.read<PostsRepository>(),
                context.read<CaptionSuggestionsRepository>(),
                context.read<ActivityRepository>(),
                context.read<SubscriptionRepository>(),
                context.read<NotificationSettingsRepository>(),
                context.read<ReferralRepository>(),
                context.read<FeedbackRepository>(),
                context.read<ConnectivityRepository>(),
              ]);
            return const SizedBox.shrink();
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      PushItApp(
        dependencies: dependencies,
        preferences: InMemoryAppPreferences(),
        router: router,
      ),
    );

    expect(found, [
      same(dependencies.clock),
      same(dependencies.auth),
      same(dependencies.accounts),
      same(dependencies.media),
      same(dependencies.posts),
      same(dependencies.captionSuggestions),
      same(dependencies.activity),
      same(dependencies.subscription),
      same(dependencies.notificationSettings),
      same(dependencies.referral),
      same(dependencies.feedback),
      same(dependencies.connectivity),
    ]);
  });

  test('test dependencies use the fixed test clock and no latency', () {
    final dependencies = testDependencies(scenario: Scenario.firstUse);

    expect(dependencies.scenario, Scenario.firstUse);
    expect(dependencies.clock.now(), testNow);
  });

  testWidgets('follows the theme mode cubit, from the stored mode', (
    tester,
  ) async {
    final router = buildAppRouter(
      access: ValueNotifier(
        const AppAccess(isOnboarded: false, isSignedIn: false),
      ),
    );
    addTearDown(router.dispose);
    final preferences = InMemoryAppPreferences(themeMode: ThemeMode.dark);

    await tester.pumpWidget(
      PushItApp(
        dependencies: testDependencies(),
        preferences: preferences,
        router: router,
      ),
    );
    ThemeMode modeOfApp() =>
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;
    expect(modeOfApp(), ThemeMode.dark);

    final context = tester.element(find.byType(MaterialApp));
    await context.read<ThemeModeCubit>().themeModeSelected(ThemeMode.system);
    await tester.pump();

    expect(modeOfApp(), ThemeMode.system);
    expect(context.read<AppPreferences>(), same(preferences));
  });

  testWidgets('shows a due assisted reminder as a notification (G1)', (
    tester,
  ) async {
    final dependencies = testDependencies();
    await dependencies.auth.signInWithGoogle();
    final notifications = _RecordingNotifications();
    final router = buildAppRouter(
      access: ValueNotifier(
        const AppAccess(isOnboarded: true, isSignedIn: true),
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      PushItApp(
        dependencies: dependencies,
        preferences: InMemoryAppPreferences(),
        router: router,
        notifications: notifications,
      ),
    );
    await tester.pumpAndSettle();
    expect(notifications.shown, isEmpty);

    final posts = dependencies.posts as FakePostsRepository;
    await posts.triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    await tester.pumpAndSettle();

    expect(notifications.shown.map((notice) => notice.reminder.postId), [
      FixtureIds.behindTheDesk,
    ]);
  });
}
