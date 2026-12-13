import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/widgets/app_checkbox.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fake_posts_repository.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';

import '../../helpers/helpers.dart';
import 'helpers/fake_reminder_notifications.dart';

/// The real app, with G1 shown on [notifications].
Future<GoRouter> _pumpApp(
  WidgetTester tester,
  Dependencies deps,
  ReminderNotifications notifications,
) async {
  // Signed in, as the router says: G1 only reminds the signed-in creator.
  await deps.auth.signInWithGoogle();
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
    PushItApp(
      dependencies: deps,
      preferences: InMemoryAppPreferences(),
      router: router,
      notifications: notifications,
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

  testWidgets('G1 → G2 → I posted it shows the post, not the page below', (
    tester,
  ) async {
    final deps = testDependencies();
    final notifications = FakeReminderNotifications();
    final router = await _pumpApp(tester, deps, notifications);
    router.go(RoutePaths.plans);
    await tester.pumpAndSettle();

    await (deps.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    await tester.pumpAndSettle();
    notifications.onResponse!((
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.tap,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I posted it'));
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      RoutePaths.libraryPostFor(FixtureIds.behindTheDesk),
    );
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

  testWidgets('F3 → G2: a waiting platform is reachable without G1', (
    tester,
  ) async {
    final deps = testDependencies();
    final router = await _pumpApp(tester, deps, FakeReminderNotifications());
    await (deps.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    router.go(RoutePaths.libraryPostFor(FixtureIds.behindTheDesk));
    await tester.pumpAndSettle();

    final postOn = find.byTooltip('Post on Instagram');
    await tester.ensureVisible(postOn);
    await tester.tap(postOn);
    await tester.pumpAndSettle();

    expect(find.text('Assisted posting'), findsOneWidget);
    expect(find.text('Post Behind the desk on Instagram'), findsOneWidget);
  });
}
