import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/fixtures/fixture_posts.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/presentation/cubit/post_detail_cubit.dart';
import 'package:pushit/features/library/presentation/views/post_detail_view.dart';

import '../../../../helpers/helpers.dart';

class _MockPostDetailCubit extends MockCubit<PostDetailState>
    implements PostDetailCubit;

Post _fixture(String id) => fixturePosts(testNow).firstWhere((p) => p.id == id);

void main() {
  late _MockPostDetailCubit cubit; // fresh for each test

  setUpAll(() {
    registerFallbackValue(PlatformId.youtube);
    registerFallbackValue(SameTime(testNow));
  });

  setUp(() {
    cubit = _MockPostDetailCubit();
    when(() => cubit.retryTapped(any())).thenAnswer((_) async {});
    when(() => cubit.reconnectAndRetryTapped(any())).thenAnswer((_) async {});
    when(() => cubit.rescheduleTapped(any())).thenAnswer((_) async {});
  });

  Future<void> pump(
    WidgetTester tester,
    TestLayout layout,
    PostDetailState state, {
    MockGoRouter? router,
  }) async {
    when(() => cubit.state).thenReturn(state);
    await tester.pumpApp(
      BlocProvider<PostDetailCubit>.value(
        value: cubit,
        child: const PostDetailView(),
      ),
      layout: layout,
      router: router,
      repositories: [
        RepositoryProvider<Clock>.value(value: FixedClock(testNow)),
      ],
    );
  }

  testAcrossLayouts('F3: a published post with its statistics', (
    tester,
    layout,
  ) async {
    await pump(
      tester,
      layout,
      PostDetailState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.morningBroll),
        showsStatistics: true,
      ),
    );

    expect(find.text('Post'), findsOneWidget);
    expect(find.text('Morning b-roll'), findsOneWidget);
    expect(find.text('Published Thu 12 Nov, 09:00'), findsOneWidget);
    expect(find.text('First light in the studio, no talking.'), findsOneWidget);
    expect(find.text('8,204'), findsOneWidget);
    expect(find.text('1,310'), findsOneWidget);
    expect(find.text('96'), findsOneWidget);
    expect(find.text('Published · 5,120 views · 702 likes'), findsOneWidget);
    expect(find.text('Statistics refreshed 2 h ago.'), findsOneWidget);
    expect(find.text('Edit everywhere'), findsOneWidget);
    expect(find.text('Delete everywhere'), findsOneWidget);
    expect(find.text('Failed on TikTok'), findsNothing);
  });

  testAcrossLayouts('F3: Bluesky counts no views, so none are shown', (
    tester,
    layout,
  ) async {
    await pump(
      tester,
      layout,
      PostDetailState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.morningBroll).copyWith(
          targets: [
            PostTarget(
              platform: PlatformId.bluesky,
              scheduledAt: testNow,
              status: TargetStatus.published,
              stats: PostStats(
                views: null,
                likes: 12,
                comments: 4,
                refreshedAt: testNow,
              ),
            ),
          ],
        ),
        showsStatistics: true,
      ),
    );

    expect(find.text('Views'), findsNothing);
    expect(find.text('Likes'), findsOneWidget);
    expect(find.text('Published · 12 likes'), findsOneWidget);
  });

  testAcrossLayouts('F3: a scheduled post can change its time', (
    tester,
    layout,
  ) async {
    await pump(
      tester,
      layout,
      PostDetailState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.studioTour),
      ),
    );
    expect(find.text('Change time'), findsOneWidget);
    expect(find.text('Edit everywhere'), findsOneWidget);
    expect(find.text('Delete everywhere'), findsOneWidget);
  });

  testAcrossLayouts('F3: without statistics on the plan', (
    tester,
    layout,
  ) async {
    await pump(
      tester,
      layout,
      PostDetailState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.morningBroll),
      ),
    );
    expect(find.text('8,204'), findsNothing);
    expect(find.text('Published · 09:00'), findsNWidgets(3));
  });

  testAcrossLayouts('F4: a failed platform offers reconnect and retry', (
    tester,
    layout,
  ) async {
    await pump(
      tester,
      layout,
      PostDetailState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.micTest),
        showsStatistics: true,
      ),
    );

    expect(find.text('Mic test'), findsOneWidget);
    expect(find.text('Failed on TikTok'), findsOneWidget);
    expect(
      find.text(
        'TikTok signed this account out. Reconnect it, then retry. '
        'The video will not be posted twice.',
      ),
      findsOneWidget,
    );
    expect(find.text('Processing'), findsOneWidget);
    expect(find.text('Failed · session expired'), findsOneWidget);
    expect(find.byTooltip('Retry on TikTok'), findsOneWidget);
    expect(find.byTooltip('Open on YouTube'), findsOneWidget);
    expect(find.text('Reconnect and retry'), findsOneWidget);
  });

  testAcrossLayouts('its icons are 20 dp, as F3 and F4 draw them', (
    tester,
    layout,
  ) async {
    await pump(
      tester,
      layout,
      PostDetailState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.micTest),
        showsStatistics: true,
      ),
    );

    for (final icon in [
      LucideIcons.rotateCw,
      LucideIcons.link,
      LucideIcons.ellipsis,
    ]) {
      expect(
        tester.getSize(find.byIcon(icon)),
        const Size.square(AppSizes.iconSmall),
        reason: '$icon',
      );
    }
  });

  testAcrossLayouts('loading', (tester, layout) async {
    await pump(
      tester,
      layout,
      const PostDetailState(status: ViewStatus.loading),
    );
    expect(find.byType(SkeletonList), findsOneWidget);
  });

  testAcrossLayouts('a deleted post says so', (tester, layout) async {
    await pump(
      tester,
      layout,
      const PostDetailState(
        status: ViewStatus.failure,
        failure: NotFoundFailure(),
      ),
    );
    expect(find.text('This post no longer exists.'), findsOneWidget);
  });

  group('interactions', () {
    final layout = testLayouts.first;

    testWidgets('a signed-out platform reconnects before retrying', (
      tester,
    ) async {
      await pump(
        tester,
        layout,
        PostDetailState(
          status: ViewStatus.ready,
          post: _fixture(FixtureIds.micTest),
        ),
      );
      // No account in this state, so no prompt: reconnect-and-retry.
      await tester.ensureVisible(find.byTooltip('Retry on TikTok'));
      await tester.tap(find.byTooltip('Retry on TikTok'));
      await tester.pumpAndSettle();
      verify(() => cubit.reconnectAndRetryTapped(PlatformId.tiktok)).called(1);

      await tester.ensureVisible(find.text('Reconnect and retry'));
      await tester.tap(find.text('Reconnect and retry'));
      await tester.pumpAndSettle();
      verify(() => cubit.reconnectAndRetryTapped(PlatformId.tiktok)).called(1);
      verifyNever(() => cubit.retryTapped(any()));
    });

    testWidgets('other failures retry directly', (tester) async {
      final micTest = _fixture(FixtureIds.micTest);
      final rejected = micTest.copyWith(
        targets: [
          for (final target in micTest.targets)
            if (target.platform == PlatformId.tiktok)
              target.copyWith(
                failureReason: () => TargetFailureReason.rejectedByPlatform,
              )
            else
              target,
        ],
      );
      await pump(
        tester,
        layout,
        PostDetailState(status: ViewStatus.ready, post: rejected),
      );
      await tester.ensureVisible(find.byTooltip('Retry on TikTok'));
      await tester.tap(find.byTooltip('Retry on TikTok'));
      verify(() => cubit.retryTapped(PlatformId.tiktok)).called(1);

      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      verify(() => cubit.retryTapped(PlatformId.tiktok)).called(1);
    });

    testWidgets('edit and delete open their screens', (tester) async {
      final router = MockGoRouter();
      when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
      await pump(
        tester,
        layout,
        PostDetailState(
          status: ViewStatus.ready,
          post: _fixture(FixtureIds.morningBroll),
        ),
        router: router,
      );
      await tester.tap(find.text('Edit everywhere'));
      verify(
        () => router.push<Object?>(
          RoutePaths.libraryPostEditFor(FixtureIds.morningBroll),
        ),
      ).called(1);
      await tester.tap(find.text('Delete everywhere'));
      verify(
        () => router.push<Object?>(
          RoutePaths.libraryPostDeleteFor(FixtureIds.morningBroll),
        ),
      ).called(1);
    });

    testWidgets('a platform waiting for the creator opens G2', (tester) async {
      final router = MockGoRouter();
      when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
      final post = _fixture(FixtureIds.behindTheDesk);
      await pump(
        tester,
        layout,
        PostDetailState(
          status: ViewStatus.ready,
          post: post.copyWith(
            targets: [
              for (final target in post.targets)
                if (target.platform == PlatformId.instagram)
                  target.copyWith(status: TargetStatus.awaitingUser)
                else
                  target,
            ],
          ),
        ),
        router: router,
      );

      final postOn = find.byTooltip('Post on Instagram');
      await tester.ensureVisible(postOn);
      await tester.tap(postOn);
      verify(
        () => router.push<Object?>(
          RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
        ),
      ).called(1);

      // The whole row, not only its button.
      await tester.tap(find.text('Waiting for you'));
      verify(
        () => router.push<Object?>(
          RoutePaths.assistedFor(FixtureIds.behindTheDesk, 'instagram'),
        ),
      ).called(1);
    });

    testWidgets('Change time opens When and saves the chosen time', (
      tester,
    ) async {
      final studioTour = _fixture(FixtureIds.studioTour);
      await pump(
        tester,
        layout,
        PostDetailState(status: ViewStatus.ready, post: studioTour),
      );
      await tester.tap(find.text('Change time'));
      await tester.pumpAndSettle();
      expect(find.text('When'), findsOneWidget);

      await tester.tap(find.text('Set time'));
      await tester.pumpAndSettle();
      verify(() => cubit.rescheduleTapped(draftFromPost(studioTour).schedule!))
          .called(1);
    });

    testWidgets('dismissing When changes nothing', (tester) async {
      await pump(
        tester,
        layout,
        PostDetailState(
          status: ViewStatus.ready,
          post: _fixture(FixtureIds.studioTour),
        ),
      );
      await tester.tap(find.text('Change time'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.text('When'), findsNothing);
      verifyNever(() => cubit.rescheduleTapped(any()));
    });

    testWidgets('More actions offers Change time too', (tester) async {
      await pump(
        tester,
        layout,
        PostDetailState(
          status: ViewStatus.ready,
          post: _fixture(FixtureIds.studioTour),
        ),
      );
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change time').last);
      await tester.pumpAndSettle();
      expect(find.text('When'), findsOneWidget);
    });

    testWidgets('no Change time once publishing has started', (tester) async {
      await pump(
        tester,
        layout,
        PostDetailState(
          status: ViewStatus.ready,
          post: _fixture(FixtureIds.morningBroll),
        ),
      );
      expect(find.text('Change time'), findsNothing);
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Change time'), findsNothing);
    });

    testWidgets('Change time waits while a new time is being saved', (
      tester,
    ) async {
      await pump(
        tester,
        layout,
        PostDetailState(
          status: ViewStatus.ready,
          post: _fixture(FixtureIds.studioTour),
          isRescheduling: true,
        ),
      );
      await tester.tap(find.text('Change time'));
      await tester.pumpAndSettle();
      expect(find.text('When'), findsNothing);
    });

    testWidgets('a failed action shows a message once', (tester) async {
      whenListen(
        cubit,
        Stream.value(
          PostDetailState(
            status: ViewStatus.ready,
            post: _fixture(FixtureIds.micTest),
            actionFailure: const NetworkFailure(),
          ),
        ),
        initialState: PostDetailState(
          status: ViewStatus.ready,
          post: _fixture(FixtureIds.micTest),
        ),
      );
      await tester.pumpApp(
        BlocProvider<PostDetailCubit>.value(
          value: cubit,
          child: const PostDetailView(),
        ),
        repositories: [
          RepositoryProvider<Clock>.value(value: FixedClock(testNow)),
        ],
      );
      await tester.pump();
      expect(find.text('That did not work. Try again.'), findsOneWidget);
      verify(() => cubit.actionFailureShown()).called(1);
    });
  });
}
