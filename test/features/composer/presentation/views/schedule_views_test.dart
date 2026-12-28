import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/widgets/app_time_wheel.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/fake/fixtures/fixture_accounts.dart';
import 'package:pushit/data/fake/fixtures/fixture_media.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';
import 'package:pushit/features/composer/presentation/cubit/schedule_sheet_cubit.dart';
import 'package:pushit/features/composer/presentation/views/check_view.dart';
import 'package:pushit/features/composer/presentation/views/scheduled_view.dart';
import 'package:pushit/features/composer/presentation/widgets/schedule_sheet.dart';

import '../../../../helpers/helpers.dart';

class _MockComposer extends MockCubit<ComposerState> implements ComposerCubit;

/// A clock the test moves on, as time passes while a sheet is open.
final class _MovingClock implements Clock {
  new(this.instant);

  DateTime instant;

  @override
  DateTime now() => instant;
}

/// The time the wheels show.
(int, int) _wheelTime(WidgetTester tester) {
  final wheel = tester.widget<AppTimeWheel>(find.byType(AppTimeWheel));
  return (wheel.hour, wheel.minute);
}

Future<void> _scrollMinutes(WidgetTester tester, int rows) async {
  await tester.drag(
    find.byKey(AppTimeWheel.minuteKey),
    Offset(0, -AppTimeWheel.itemExtent * rows),
  );
  await tester.pumpAndSettle();
}

final VideoAsset _video = fixtureVideo('gallery-studio-tour');
final DateTime _at = DateTime(2026, 11, 17, 19);

final ComposerState _checking = ComposerState(
  draft: PostDraft(
    video: _video,
    platforms: const {
      PlatformId.youtube,
      PlatformId.instagram,
      PlatformId.tiktok,
      PlatformId.facebook,
    },
  ),
  accounts: fixtureAccounts(testNow),
  plan: proPlan,
  hasPlatformChoice: true,
);

final Post _scheduled = Post(
  id: 'post-1',
  video: _video,
  caption: 'Studio tour',
  targets: [
    for (final platform in [
      PlatformId.youtube,
      PlatformId.instagram,
      PlatformId.tiktok,
    ])
      PostTarget(
        platform: platform,
        scheduledAt: _at,
        status: TargetStatus.scheduled,
      ),
  ],
  isDraft: false,
  createdAt: testNow,
  updatedAt: testNow,
);

void main() {
  late _MockComposer composer; // fresh for each test

  setUp(() => composer = _MockComposer());

  Future<void> pump(
    WidgetTester tester,
    Widget child,
    ComposerState state, {
    TestLayout? layout,
    MockGoRouter? router,
  }) {
    when(() => composer.state).thenReturn(state);
    return tester.pumpApp(
      BlocProvider<ComposerCubit>.value(value: composer, child: child),
      layout: layout,
      router: router,
      repositories: [
        RepositoryProvider<Clock>.value(value: FixedClock(testNow)),
      ],
    );
  }

  testWidgets('D8: a reconnect that failed says so, once', (tester) async {
    whenListen(
      composer,
      Stream.value(
        _checking.copyWith(reconnectFailure: () => const NetworkFailure()),
      ),
      initialState: _checking,
    );
    await pump(tester, const CheckView(), _checking);
    await tester.pump();
    expect(find.text('Could not reconnect. Please try again.'), findsOneWidget);
    verify(() => composer.reconnectFailureShown()).called(1);
  });

  testAcrossLayouts('D8: one row per platform, with its fix', (
    tester,
    layout,
  ) async {
    await pump(tester, const CheckView(), _checking, layout: layout);
    expect(
      find.text("Your video against each platform's limits."),
      findsOneWidget,
    );
    expect(find.text('Ready'), findsNWidgets(2));
    expect(find.text('Too long: 1:42, limit is 1:30'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.text('3 problems to fix before scheduling.'), findsOneWidget);
    expect(find.text('Continue with 2 platforms'), findsOneWidget);
    expect(find.text('Back to post'), findsOneWidget);
  });

  testWidgets('D8: commercial content on TikTok asks for its kind', (
    tester,
  ) async {
    final draft = _checking.draft;
    await pump(
      tester,
      const CheckView(),
      _checking.copyWith(
        draft: draft.copyWith(
          platforms: {PlatformId.youtube, PlatformId.tiktok},
          tiktok: const TikTokSettings(
            privacy: TikTokPrivacy.onlyMe,
            isCommercial: true,
          ),
        ),
        accounts: [
          for (final account in fixtureAccounts(testNow))
            account.copyWith(health: AccountHealth.connected),
        ],
      ),
    );
    expect(find.text('Choose what the video promotes'), findsOneWidget);
    expect(find.text('Choose'), findsOneWidget);
  });

  testAcrossLayouts("D8: a text too long opens that platform's own", (
    tester,
    layout,
  ) async {
    final router = MockGoRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
    await pump(
      tester,
      const CheckView(),
      _checking.copyWith(
        draft: PostDraft(
          video: _video,
          caption: 'a' * 2201,
          platforms: const {PlatformId.youtube, PlatformId.instagram},
        ),
      ),
      layout: layout,
      router: router,
    );
    expect(
      find.text('Text too long: 2,201 characters, limit is 2,200'),
      findsOneWidget,
    );
    expect(find.text('Continue with 1 platform'), findsOneWidget);

    await tester.tap(find.text('Shorten'));
    verify(
      () => router.push<Object?>('/compose/post/captions?platform=instagram'),
    ).called(1);
  });

  testAcrossLayouts('D13: when, where, and the assisted reminder', (
    tester,
    layout,
  ) async {
    await pump(
      tester,
      const ScheduledView(),
      ComposerState(
        scheduledPost: _scheduled,
        accounts: fixtureAccounts(testNow),
      ),
      layout: layout,
    );
    expect(find.text('Scheduled'), findsOneWidget);
    expect(
      find.text(
        'Tue 17 Nov at 19:00 on YouTube. Instagram and TikTok are '
        'assisted, so we will remind you at 19:00.',
      ),
      findsOneWidget,
    );
    expect(find.text('View in calendar'), findsOneWidget);
    expect(find.text('New post'), findsOneWidget);
    expect(find.textContaining('a few minutes'), findsNothing);
  });

  testWidgets('D13: a post TikTok receives may take minutes to appear', (
    tester,
  ) async {
    await pump(
      tester,
      const ScheduledView(),
      ComposerState(
        scheduledPost: _scheduled,
        accounts: [
          for (final account in fixtureAccounts(testNow))
            if (account.platform == PlatformId.tiktok)
              account.copyWith(
                mode: AccountMode.automatic,
                health: AccountHealth.connected,
              )
            else
              account,
        ],
      ),
    );
    expect(
      find.text('Once posted, it may take a few minutes to appear on TikTok.'),
      findsOneWidget,
    );
  });

  group('D9 and D10', () {
    Future<void> pumpSheet(
      WidgetTester tester, {
      ScheduleChoice? initial,
      TestLayout? layout,
    }) => tester.pumpApp(
      Scaffold(
        body: SingleChildScrollView(
          child: BlocProvider(
            create: (_) => ScheduleSheetCubit(
              platforms: const {PlatformId.youtube, PlatformId.tiktok},
              now: testNow,
              initial: initial,
            ),
            child: const ScheduleSheet(),
          ),
        ),
      ),
      layout: layout,
      repositories: [
        RepositoryProvider<Clock>.value(value: FixedClock(testNow)),
      ],
    );

    testAcrossLayouts('D9: one time, on hour and minute wheels', (
      tester,
      layout,
    ) async {
      await pumpSheet(tester, initial: SameTime(_at), layout: layout);
      expect(find.text('One time'), findsOneWidget);
      expect(_wheelTime(tester), (19, 0));
      expect(find.text('Tue 17 Nov · your local time'), findsOneWidget);
      expect(find.text('Set time'), findsOneWidget);
    });

    testWidgets('D9: the minute wheel moves one minute per row', (
      tester,
    ) async {
      await pumpSheet(tester, initial: SameTime(_at));
      await _scrollMinutes(tester, 7);
      expect(_wheelTime(tester), (19, 7));
    });

    testAcrossLayouts('D10: per platform', (tester, layout) async {
      await pumpSheet(
        tester,
        initial: PerPlatform({
          PlatformId.youtube: _at,
          PlatformId.tiktok: _at.add(const Duration(minutes: 90)),
        }),
        layout: layout,
      );
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('20:30'), findsOneWidget);
      expect(find.text('Set times'), findsOneWidget);
    });

    testWidgets('D10: the wheels show the platform being edited', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        initial: PerPlatform({
          PlatformId.youtube: _at,
          PlatformId.tiktok: _at.add(const Duration(minutes: 90)),
        }),
      );
      expect(_wheelTime(tester), (19, 0));

      await tester.tap(find.text('TikTok'));
      await tester.pumpAndSettle();
      expect(_wheelTime(tester), (20, 30));

      await _scrollMinutes(tester, 1);
      expect(find.text('20:31'), findsOneWidget);
      expect(find.text('19:00'), findsOneWidget);
    });

    testWidgets('a past time cannot be set', (tester) async {
      await pumpSheet(tester, initial: SameTime(testNow));
      expect(find.text('Pick a time later than now.'), findsOneWidget);
    });
  });

  group('the When sheet, opened', () {
    Future<_MovingClock> open(
      WidgetTester tester, {
      required Set<PlatformId> platforms,
      ScheduleChoice? initial,
      void Function(ScheduleChoice?)? onClosed,
      TestLayout? layout,
    }) async {
      final clock = _MovingClock(testNow);
      await tester.pumpApp(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final choice = await showScheduleSheet(
                    context,
                    platforms: platforms,
                    initial: initial,
                  );
                  onClosed?.call(choice);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        layout: layout,
        repositories: [RepositoryProvider<Clock>.value(value: clock)],
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return clock;
    }

    testAcrossLayouts('D10 fits with every platform', (tester, layout) async {
      await open(
        tester,
        platforms: PlatformId.values.toSet(),
        initial: PerPlatform({
          for (final platform in PlatformId.values) platform: _at,
        }),
        layout: layout,
      );
      expect(find.byType(AppTimeWheel), findsOneWidget);
      expect(find.text('Set times'), findsOneWidget);
    });

    testWidgets('dragging the wheel down turns it, not the sheet away', (
      tester,
    ) async {
      await open(
        tester,
        platforms: const {PlatformId.youtube},
        initial: SameTime(_at),
      );
      await tester.drag(
        find.byKey(AppTimeWheel.hourKey),
        const Offset(0, AppTimeWheel.itemExtent * 2),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleSheet), findsOneWidget);
      expect(_wheelTime(tester), (17, 0));
    });

    testWidgets('Set gives the time to the minute', (tester) async {
      ScheduleChoice? chosen;
      await open(
        tester,
        platforms: const {PlatformId.youtube},
        initial: SameTime(_at),
        onClosed: (choice) => chosen = choice,
      );
      await _scrollMinutes(tester, 7);
      await tester.tap(find.text('Set time'));
      await tester.pumpAndSettle();
      expect(chosen, SameTime(DateTime(2026, 11, 17, 19, 7)));
    });

    testWidgets('Set checks the time again: it may have passed meanwhile', (
      tester,
    ) async {
      ScheduleChoice? chosen;
      var closed = false;
      final soon = testNow.add(const Duration(minutes: 2));
      final clock = await open(
        tester,
        platforms: const {PlatformId.youtube},
        initial: SameTime(soon),
        onClosed: (choice) {
          closed = true;
          chosen = choice;
        },
      );
      expect(find.text('Pick a time later than now.'), findsNothing);

      clock.instant = soon;
      await tester.tap(find.text('Set time'));
      await tester.pumpAndSettle();

      expect(closed, isFalse);
      expect(chosen, isNull);
      expect(find.text('Pick a time later than now.'), findsOneWidget);
    });
  });
}
