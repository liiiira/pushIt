import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fake_posts_repository.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/fixtures/fixture_media.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/assisted.dart';

import '../../helpers/helpers.dart';
import 'helpers/fake_reminder_notifications.dart';

/// Records each hand-off to a platform's app.
final class _Videos implements AssistedVideoRepository {
  final List<(PlatformId, String?, String)> opened = [];

  @override
  Future<OpenedWith> open(
    PlatformId platform, {
    String? videoId,
    String caption = '',
  }) async {
    opened.add((platform, videoId, caption));
    return OpenedWith.app;
  }

  @override
  Future<void> openPage(PlatformId platform, Uri page) async {}

  @override
  Future<void> keep(String videoId, String filePath) async {}

  @override
  Future<bool> has(String videoId) async => true;

  @override
  Future<void> keepOnly(Set<String> videoIds) async {}

  @override
  Future<void> clear() async {}
}

void main() {
  late Dependencies deps; // fresh for each test
  late FakeReminderNotifications notifications; // fresh for each test
  late MockGoRouter router; // fresh for each test
  late List<String> copied; // fresh for each test
  late List<String> launched; // fresh for each test

  setUpAll(() => registerFallbackValue(const AssistedEntry()));

  setUp(() {
    deps = testDependencies();
    notifications = FakeReminderNotifications();
    router = MockGoRouter();
    copied = [];
    launched = [];
    when(() => router.push<Object?>(any(), extra: any(named: 'extra')))
        .thenAnswer((_) async => null);
  });

  /// Signed in by default: G1 only reminds the signed-in creator.
  Future<void> pump(
    WidgetTester tester, {
    _Videos? videos,
    bool signedIn = true,
  }) async {
    if (signedIn) await deps.auth.signInWithGoogle();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(
            (call.arguments as Map<Object?, Object?>)['text']! as String,
          );
        }
        return null;
      },
    );
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (
      call,
    ) async {
      launched.add((call.arguments as Map<Object?, Object?>)['url']! as String);
      return true;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(SystemChannels.platform, null)
        ..setMockMethodCallHandler(launcher, null);
    });
    await tester.pumpApp(
      AssistedReminderListener(
        router: router,
        notifications: notifications,
        child: const SizedBox(),
      ),
      repositories: [
        ...repositoryProvidersOf(deps),
        if (videos != null)
          RepositoryProvider<AssistedVideoRepository>.value(value: videos),
      ],
    );
    await tester.pump();
  }

  Future<void> remindBehindTheDesk(WidgetTester tester) async {
    await (deps.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    await tester.pump();
  }

  testWidgets('asks for the permission only before the first reminder', (
    tester,
  ) async {
    await pump(tester);
    expect(notifications.onResponse, isNotNull);
    expect(notifications.permissionRequests, 0, reason: 'nothing to show yet');
    expect(notifications.shown, isEmpty);

    await remindBehindTheDesk(tester);
    expect(notifications.permissionRequests, 1);

    await (deps.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.studioTour,
      PlatformId.instagram,
    );
    await tester.pump();
    expect(notifications.shown, hasLength(2));
    expect(notifications.permissionRequests, 1, reason: 'asked once');
  });

  group('signing out', () {
    testWidgets('removes every notification of the app', (tester) async {
      await pump(tester);
      await remindBehindTheDesk(tester);
      expect(notifications.allCancelled, 0);

      await deps.auth.signOut();
      await tester.pump();

      expect(notifications.allCancelled, 1);
    });

    testWidgets('no reminder shows while signed out', (tester) async {
      await pump(tester);
      await deps.auth.signOut();
      await tester.pump();

      await remindBehindTheDesk(tester);
      await (deps.posts as FakePostsRepository).triggerAssistedReminder(
        FixtureIds.studioTour,
        PlatformId.instagram,
      );
      await tester.pump();

      expect(notifications.shown, isEmpty);
    });

    testWidgets('signed in after the start, the next change reminds', (
      tester,
    ) async {
      // As on the fakes: the posts arrive before anyone signs in.
      await pump(tester, signedIn: false);
      await deps.auth.signInWithGoogle();
      await tester.pump();

      await remindBehindTheDesk(tester);

      expect(
        notifications.shown.single.reminder.postId,
        FixtureIds.behindTheDesk,
      );
    });

    testWidgets('the next account starts a new baseline', (tester) async {
      await pump(tester);
      await deps.auth.signOut();
      await tester.pump();
      await deps.auth.signIn(email: 'other@example.com', password: 'secret');
      await tester.pump();

      // The new account's first posts: what already waits is not notified.
      await remindBehindTheDesk(tester);
      expect(notifications.shown, isEmpty);

      await (deps.posts as FakePostsRepository).triggerAssistedReminder(
        FixtureIds.studioTour,
        PlatformId.instagram,
      );
      await tester.pump();
      expect(notifications.shown.single.reminder.postId, FixtureIds.studioTour);
    });
  });

  testWidgets('nothing is shown when assisted reminders are off (H4)', (
    tester,
  ) async {
    final settings = deps.notificationSettings;
    final current = (await tester.runAsync(settings.load))!;
    await tester.runAsync(
      () => settings.save(current.copyWith(assisted: false)),
    );
    await pump(tester);

    await remindBehindTheDesk(tester);

    expect(notifications.shown, isEmpty);
    expect(notifications.permissionRequests, 0);
  });

  testWidgets('G1: shows the reminder when a platform starts waiting', (
    tester,
  ) async {
    await pump(tester);
    await remindBehindTheDesk(tester);

    final notice = notifications.shown.single;
    expect(notice.reminder.postId, FixtureIds.behindTheDesk);
    expect(notice.title, 'Ready to post on Instagram');
    expect(
      notice.body,
      'Tap to post Behind the desk on Instagram. Your caption is copied.',
    );
    expect(notice.openLabel, 'Open Instagram');
    expect(notice.remindLabel, 'Remind me in 30 min');

    // The same state again does not remind twice.
    await (deps.posts as FakePostsRepository).triggerAssistedReminder(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    await tester.pump();
    expect(notifications.shown, hasLength(1));
  });

  testWidgets('a tap copies the caption and opens G2', (tester) async {
    await pump(tester);
    await remindBehindTheDesk(tester);

    notifications.onResponse!((
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.tap,
    ));
    await tester.pump();

    expect(copied, ['Behind the desk\nWhere every edit happens.']);
    verify(
      () => router.push<Object?>(
        RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
        extra: const AssistedEntry(isCaptionCopied: true, isFromReminder: true),
      ),
    ).called(1);
    expect(launched, isEmpty, reason: 'a tap only opens the steps');
  });

  testWidgets('"Open Instagram" also opens the platform', (tester) async {
    await pump(tester);
    await remindBehindTheDesk(tester);

    notifications.onResponse!((
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.open,
    ));
    await tester.pump();

    verify(
      () => router.push<Object?>(
        RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
        extra: const AssistedEntry(
          isCaptionCopied: true,
          isAppOpened: true,
          isFromReminder: true,
        ),
      ),
    ).called(1);
    expect(copied, ['Behind the desk\nWhere every edit happens.']);
    expect(launched, ['https://www.instagram.com']);
  });

  testWidgets('"Open Instagram" hands over the video kept on the phone', (
    tester,
  ) async {
    final videos = _Videos();
    await pump(tester, videos: videos);
    await remindBehindTheDesk(tester);

    notifications.onResponse!((
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.open,
    ));
    await tester.pump();

    expect(videos.opened, [
      (
        PlatformId.instagram,
        fixtureBehindTheDeskVideo.id,
        'Behind the desk\nWhere every edit happens.',
      ),
    ]);
  });

  testWidgets('"Remind me in 30 min" snoozes', (tester) async {
    await pump(tester);
    await remindBehindTheDesk(tester);

    notifications.onResponse!((
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.remind,
    ));
    await tester.pump();

    final post = await tester.runAsync(
      () => deps.posts
          .watchPost(FixtureIds.behindTheDesk)
          .firstWhere((_) => true),
    );
    final target = post!.targetFor(PlatformId.instagram)!;
    expect(target.status, TargetStatus.scheduled);
    expect(target.scheduledAt, testNow.add(const Duration(minutes: 30)));
    verifyNever(() => router.push<Object?>(any(), extra: any(named: 'extra')));
  });

  testWidgets('a reminder handled in the app leaves the tray', (tester) async {
    await pump(tester);
    await remindBehindTheDesk(tester);
    final shown = notifications.shown.single.reminder;

    await deps.posts.confirmAssisted(
      FixtureIds.behindTheDesk,
      PlatformId.instagram,
    );
    await tester.pump();

    expect(notifications.cancelled, [shown.notificationId]);
  });

  testWidgets('a tap that started the app copies the caption, opens G2', (
    tester,
  ) async {
    notifications.launch = (
      postId: FixtureIds.behindTheDesk,
      platform: PlatformId.instagram,
      action: ReminderAction.tap,
    );
    await pump(tester);

    expect(copied, [
      'Behind the desk\nWhere every edit happens.',
    ], reason: 'it waits for the posts, which load after a cold start');
    verify(
      () => router.push<Object?>(
        RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
        extra: const AssistedEntry(isCaptionCopied: true, isFromReminder: true),
      ),
    ).called(1);
  });
}
