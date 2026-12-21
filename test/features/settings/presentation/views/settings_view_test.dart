import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/app_info.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/theme_mode/theme_mode_cubit.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/features/settings/presentation/pages/settings_page.dart';

import '../../../../helpers/helpers.dart';

Future<(Dependencies, MockGoRouter)> _pump(
  WidgetTester tester, {
  Scenario scenario = Scenario.populated,
  TestLayout? layout,
}) async {
  final dependencies = testDependencies(scenario: scenario);
  await tester.runAsync(dependencies.auth.signInWithGoogle);
  final router = MockGoRouter();
  when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
  await tester.pumpApp(
    BlocProvider(
      create: (_) => ThemeModeCubit(InMemoryAppPreferences()),
      child: const SettingsPage(),
    ),
    layout: layout,
    router: router,
    repositories: repositoryProvidersOf(dependencies),
  );
  await tester.pump();
  await tester.pump();
  return (dependencies, router);
}

Future<bool> _isSignedIn(WidgetTester tester, Dependencies dependencies) async {
  final user = await tester.runAsync(() => dependencies.auth.watchUser().first);
  return user != null;
}

void main() {
  testAcrossLayouts('H1: profile, plan usage and every setting', (
    tester,
    layout,
  ) async {
    await _pump(tester, scenario: Scenario.freeLimit, layout: layout);

    for (final text in [
      'Settings',
      'LB',
      'Lyes B.',
      'lyes@example.com',
      'Free plan',
      'See plans',
      '10 of 10 videos this month · 3 of 3 accounts',
      'Notifications',
      'Invite a creator',
      'Send feedback',
      'Appearance',
      'Light',
      'Help',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    for (final text in [
      'Developer',
      'Sign out',
      'Delete account',
      'pushIt $appVersion',
    ]) {
      await tester.scrollUntilVisible(find.text(text), 100);
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('H1 menu icons are 20 dp, as the design draws them', (
    tester,
  ) async {
    await _pump(tester);

    expect(
      tester.getSize(find.byIcon(LucideIcons.bell)),
      const Size.square(AppSizes.iconSmall),
    );
  });

  testWidgets('H1 on Pro: unlimited videos', (tester) async {
    await _pump(tester);

    expect(find.text('Pro plan'), findsOneWidget);
    expect(find.text('Unlimited videos · 4 of 10 accounts'), findsOneWidget);
  });

  testWidgets('opens the plans and each setting', (tester) async {
    final (_, router) = await _pump(tester);

    for (final (label, path) in [
      ('See plans', RoutePaths.plans),
      ('Notifications', RoutePaths.notificationSettings),
      ('Invite a creator', RoutePaths.invite),
      ('Send feedback', RoutePaths.feedback),
      ('Appearance', RoutePaths.appearance),
      ('Developer', RoutePaths.developer),
    ]) {
      await tester.scrollUntilVisible(find.text(label), 100);
      await tester.tap(find.text(label));
      verify(() => router.push<Object?>(path)).called(1);
    }
  });

  testWidgets('signs out', (tester) async {
    final (dependencies, _) = await _pump(tester);

    await tester.scrollUntilVisible(find.text('Sign out'), 100);
    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(await _isSignedIn(tester, dependencies), isFalse);
  });

  testAcrossLayouts('H7: deletes the account after asking', (
    tester,
    layout,
  ) async {
    final (dependencies, _) = await _pump(tester, layout: layout);

    await tester.scrollUntilVisible(find.text('Delete account'), 100);
    await tester.ensureVisible(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.text('Delete your account?'), findsOneWidget);
    expect(
      find.text(
        'This deletes your pushIt account, schedule and library. Videos '
        'already published stay on the platforms unless you delete them '
        'first.',
      ),
      findsOneWidget,
    );
    expect(find.text('Keep account'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();

    expect(await _isSignedIn(tester, dependencies), isFalse);
  });

  testWidgets('keeps the account', (tester) async {
    final (dependencies, _) = await _pump(tester);

    await tester.scrollUntilVisible(find.text('Delete account'), 100);
    await tester.ensureVisible(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep account'));
    await tester.pumpAndSettle();

    expect(await _isSignedIn(tester, dependencies), isTrue);
  });

  testWidgets('Help says it is coming', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Help'));
    await tester.pump();

    expect(find.text('Help is coming soon.'), findsOneWidget);
  });
}
