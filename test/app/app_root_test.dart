import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app_root.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/dev_tools.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/data/remote/device_connectivity_repository.dart';
import 'package:pushit/data/remote/remote_accounts_repository.dart';
import 'package:pushit/data/remote/remote_activity_repository.dart';
import 'package:pushit/data/remote/remote_auth_repository.dart';
import 'package:pushit/data/remote/remote_feedback_repository.dart';
import 'package:pushit/data/remote/remote_notification_settings_repository.dart';
import 'package:pushit/data/remote/remote_referral_repository.dart';
import 'package:pushit/data/remote/remote_subscription_repository.dart';
import 'package:pushit/domain/domain.dart';

import '../helpers/helpers.dart';

Future<BuildContext> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    AppRoot(
      preferences: InMemoryAppPreferences(isOnboarded: true),
      clock: FixedClock(testNow),
      initialScenario: Scenario.populated,
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(Navigator).last);
}

void main() {
  testWidgets('offers every scenario and starts on the one asked', (
    tester,
  ) async {
    final context = await _pump(tester);
    final devTools = context.read<DevTools?>()!;

    expect(devTools.scenarioNames, Scenario.values.map((s) => s.name));
    expect(devTools.scenarioName, 'populated');
  });

  testWidgets('switches scenario and stays signed in', (tester) async {
    var context = await _pump(tester);
    await context.read<AuthRepository>().signInWithGoogle();
    await tester.pumpAndSettle();
    expect(find.text('Studio tour, part 2'), findsOneWidget);

    await context.read<DevTools?>()!.switchScenario('firstUse');
    await tester.pumpAndSettle();

    expect(find.text('Three steps to your first post'), findsOneWidget);
    context = tester.element(find.byType(Navigator).last);
    expect(context.read<DevTools?>()!.scenarioName, 'firstUse');
  });

  testWidgets('a switch while signed out stays signed out', (tester) async {
    final context = await _pump(tester);

    await context.read<DevTools?>()!.switchScenario('freeLimit');
    await tester.pumpAndSettle();

    expect(find.text('Welcome back.'), findsOneWidget);
  });

  testWidgets('simulates the assisted reminder and points at G2', (
    tester,
  ) async {
    final context = await _pump(tester);

    final location = await context
        .read<DevTools?>()!
        .simulateAssistedReminder();
    await tester.pumpAndSettle();

    expect(
      location,
      RoutePaths.assistedFor(
        FixtureIds.behindTheDesk,
        PlatformId.instagram.name,
      ),
    );
    final post = await tester.runAsync(
      () => context
          .read<PostsRepository>()
          .watchPost(FixtureIds.behindTheDesk)
          .first,
    );
    expect(
      post!.targetFor(PlatformId.instagram)?.status,
      TargetStatus.awaitingUser,
    );
  });

  group('on the remote API', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    Future<BuildContext> pumpRemote(WidgetTester tester) async {
      await tester.pumpWidget(
        AppRoot(
          preferences: InMemoryAppPreferences(isOnboarded: true),
          clock: FixedClock(testNow),
          initialScenario: Scenario.populated,
          remoteApiBaseUrl: 'http://localhost:1',
        ),
      );
      await tester.pumpAndSettle();
      return tester.element(find.byType(Navigator).last);
    }

    testWidgets('signs in and connects accounts over the API, no scenarios', (
      tester,
    ) async {
      final context = await pumpRemote(tester);

      expect(context.read<AuthRepository>(), isA<RemoteAuthRepository>());
      expect(
        context.read<AccountsRepository>(),
        isA<RemoteAccountsRepository>(),
      );
      expect(
        context.read<SubscriptionRepository>(),
        isA<RemoteSubscriptionRepository>(),
      );
      expect(
        context.read<ReferralRepository>(),
        isA<RemoteReferralRepository>(),
      );
      expect(
        context.read<ActivityRepository>(),
        isA<RemoteActivityRepository>(),
      );
      expect(
        context.read<NotificationSettingsRepository>(),
        isA<RemoteNotificationSettingsRepository>(),
      );
      expect(
        context.read<FeedbackRepository>(),
        isA<RemoteFeedbackRepository>(),
      );
      expect(
        context.read<ConnectivityRepository>(),
        isA<DeviceConnectivityRepository>(),
      );
      expect(context.read<DevTools?>(), isNull);
    });

    testWidgets('opens signed out when nothing is stored', (tester) async {
      await pumpRemote(tester);

      expect(find.text('Welcome back.'), findsOneWidget);
    });
  });
}
