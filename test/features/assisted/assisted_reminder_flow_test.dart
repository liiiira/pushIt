import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/widgets/app_checkbox.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fake_posts_repository.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';

import '../../helpers/helpers.dart';
import 'helpers/fake_reminder_notifications.dart';

/// The app as `PushItApp` builds it, with G1's listener wrapping the
/// router's child: the hook asked of A in #31.
Future<GoRouter> _pumpApp(
  WidgetTester tester,
  Dependencies deps,
  ReminderNotifications notifications,
) async {
  final router = buildAppRouter(
    access: ValueNotifier(const AppAccess(isOnboarded: true, isSignedIn: true)),
  );
  addTearDown(router.dispose);
  // The clipboard, as on a device.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (_) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: repositoryProvidersOf(deps),
      child: MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => AssistedReminderListener(
          router: router,
          notifications: notifications,
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('G1 → G2: the reminder opens the steps, caption copied', (
    tester,
  ) async {
    final deps = testDependencies();
    final notifications = FakeReminderNotifications();
    await _pumpApp(tester, deps, notifications);

    await (deps.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    await tester.pumpAndSettle();
    expect(notifications.shown.single.title, 'Ready to post on Instagram');

    notifications.onResponse!((
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.tap,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Assisted posting'), findsOneWidget);
    final ticks = tester.widgetList<AppCheckbox>(find.byType(AppCheckbox));
    expect(ticks.first.value, isTrue, reason: 'the caption is copied');

    await tester.tap(find.text('I posted it'));
    await tester.pumpAndSettle();
    expect(find.text('Assisted posting'), findsNothing);
    expect(notifications.cancelled, [
      notifications.shown.single.reminder.notificationId,
    ], reason: 'posted: the notification goes');
  });

  testWidgets('G1 "Remind me in 30 min" stays where the creator is', (
    tester,
  ) async {
    final deps = testDependencies();
    final notifications = FakeReminderNotifications();
    final router = await _pumpApp(tester, deps, notifications);
    final before = router.state.uri.toString();

    await (deps.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    await tester.pumpAndSettle();
    notifications.onResponse!((
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.remind,
    ));
    await tester.pumpAndSettle();

    expect(router.state.uri.toString(), before);
    expect(before, isNot(startsWith(RoutePaths.assistedFor('', ''))));
  });
}
