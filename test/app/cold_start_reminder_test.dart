import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/router/app_access_notifier.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/widgets/app_checkbox.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';

import '../features/assisted/helpers/fake_reminder_notifications.dart';
import '../helpers/helpers.dart';

void main() {
  // #55 step 7: the fakes start signed out, as on a device after a cold start.
  testWidgets('a G1 tap that starts the app opens G2 after sign-in', (
    tester,
  ) async {
    String? clipboard;
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard =
              (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final deps = testDependencies();
    final preferences = InMemoryAppPreferences(isOnboarded: true);
    final access = AppAccessNotifier(preferences: preferences, auth: deps.auth);
    addTearDown(access.dispose);
    final router = buildAppRouter(access: access);
    addTearDown(router.dispose);
    final notifications = FakeReminderNotifications()
      ..launch = (
        postId: FixtureIds.behindTheDesk,
        platform: PlatformId.instagram,
        action: ReminderAction.tap,
      );

    await tester.pumpWidget(
      PushItApp(
        dependencies: deps,
        preferences: preferences,
        router: router,
        notifications: notifications,
      ),
    );
    await tester.pumpAndSettle();
    expect(router.state.uri.path, RoutePaths.signIn);

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(
      router.state.uri.path,
      RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
    );
    final ticks = tester.widgetList<AppCheckbox>(find.byType(AppCheckbox));
    expect(ticks.first.value, isTrue, reason: 'the caption is copied');
    expect(clipboard, 'Behind the desk\nWhere every edit happens.');

    router.pop();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, RoutePaths.home);
  });
}
