import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/fixtures/fixture_posts.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/presentation/cubit/assisted_cubit.dart';
import 'package:pushit/features/assisted/presentation/views/assisted_view.dart';

import '../../helpers/helpers.dart';

class _MockAssisted extends MockCubit<AssistedState> implements AssistedCubit;

Post _fixture(String id) => fixturePosts(testNow).firstWhere((p) => p.id == id);

void main() {
  late _MockAssisted cubit; // fresh for each test

  setUp(() {
    cubit = _MockAssisted();
    when(() => cubit.confirmTapped()).thenAnswer((_) async {});
    when(() => cubit.remindTapped()).thenAnswer((_) async {});
    when(() => cubit.openTapped()).thenAnswer((_) async {});
  });

  Future<void> pump(
    WidgetTester tester,
    AssistedState state, {
    required PlatformId platform,
    required AssistedMode mode,
    TestLayout? layout,
  }) {
    when(() => cubit.state).thenReturn(state);
    return tester.pumpApp(
      BlocProvider<AssistedCubit>.value(
        value: cubit,
        child: AssistedView(platform: platform, mode: mode),
      ),
      layout: layout,
    );
  }

  testAcrossLayouts('G2: steps to post on Instagram', (tester, layout) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.behindTheDesk),
        ticked: const {0},
      ),
      platform: PlatformId.instagram,
      mode: AssistedMode.post,
      layout: layout,
    );
    expect(find.text('Assisted posting'), findsOneWidget);
    expect(find.text('Post Behind the desk on Instagram'), findsOneWidget);
    expect(find.text('Caption copied to the clipboard'), findsOneWidget);
    expect(
      find.text('Instagram opens: pick the video from your gallery'),
      findsOneWidget,
    );
    expect(find.text('Paste the caption and post'), findsOneWidget);
    expect(find.text('Open Instagram'), findsOneWidget);
    expect(find.text('I posted it'), findsOneWidget);
    expect(find.text('Remind me in 30 min'), findsOneWidget);
  });

  testWidgets('a post that is gone says so', (tester) async {
    await pump(
      tester,
      const AssistedState(
        status: ViewStatus.failure,
        failure: NotFoundFailure(),
      ),
      platform: PlatformId.tiktok,
      mode: AssistedMode.post,
    );
    expect(find.text('There is nothing to do here any more.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('any other failure offers to try again', (tester) async {
    when(() => cubit.started()).thenReturn(null);
    await pump(
      tester,
      const AssistedState(
        status: ViewStatus.failure,
        failure: NetworkFailure(),
      ),
      platform: PlatformId.tiktok,
      mode: AssistedMode.post,
    );
    expect(find.text('There is nothing to do here any more.'), findsNothing);
    await tester.tap(find.text('Try again'));
    verify(() => cubit.started()).called(1);
  });

  testAcrossLayouts('G3: steps to delete on TikTok', (tester, layout) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.morningBroll),
      ),
      platform: PlatformId.tiktok,
      mode: AssistedMode.delete,
      layout: layout,
    );
    expect(find.text('Delete on TikTok'), findsOneWidget);
    expect(find.text('Remove Morning b-roll from TikTok'), findsOneWidget);
    expect(
      find.text(
        'TikTok does not let apps delete videos. Open it, delete the video '
        'there, then confirm here.',
      ),
      findsOneWidget,
    );
    expect(find.text('TikTok opens on this video'), findsOneWidget);
    expect(find.text('Delete it from the video menu'), findsOneWidget);
    expect(find.text('I deleted it'), findsOneWidget);
    expect(find.text('Keep it on TikTok'), findsOneWidget);
  });

  testWidgets('G2 with the video on this phone: the app opens with it', (
    tester,
  ) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.behindTheDesk),
        hasVideoOnPhone: true,
      ),
      platform: PlatformId.instagram,
      mode: AssistedMode.post,
    );

    expect(find.text('Instagram opens with your video'), findsOneWidget);
    expect(
      find.text('Instagram opens: pick the video from your gallery'),
      findsNothing,
    );
  });

  testWidgets('G2 on TikTok lists the settings to set there', (tester) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.studioTour),
      ),
      platform: PlatformId.tiktok,
      mode: AssistedMode.post,
    );

    final card = find.text('Set the same in TikTok');
    await tester.scrollUntilVisible(card, 100);
    expect(card, findsOneWidget);
    for (final (setting, value) in [
      ('Who can see this video', 'Everyone'),
      ('Comments', 'On'),
      ('Duet', 'Off'),
      ('Stitch', 'Off'),
      ('Commercial content', 'Off'),
    ]) {
      final row = find.ancestor(
        of: find.text(setting),
        matching: find.byType(AppListRow),
      );
      await tester.scrollUntilVisible(row, 100);
      expect(
        find.descendant(of: row, matching: find.text(value)),
        findsOneWidget,
        reason: setting,
      );
    }
    expect(find.text('Your brand'), findsNothing);
    expect(find.text('Branded content'), findsNothing);
  });

  testWidgets('G2 on TikTok says which kind of commercial content', (
    tester,
  ) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.studioTour).copyWith(
          tiktok: () => const TikTokSettings(
            privacy: TikTokPrivacy.everyone,
            isCommercial: true,
            brandedContent: true,
          ),
        ),
      ),
      platform: PlatformId.tiktok,
      mode: AssistedMode.post,
    );

    for (final (setting, value) in [
      ('Commercial content', 'On'),
      ('Your brand', 'Off'),
      ('Branded content', 'On'),
    ]) {
      final row = find.widgetWithText(AppListRow, setting);
      await tester.scrollUntilVisible(row, 100);
      expect(
        find.descendant(of: row, matching: find.text(value)),
        findsOneWidget,
        reason: setting,
      );
    }
  });

  testWidgets('the TikTok card lines its heading up with its rows', (
    tester,
  ) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.studioTour),
      ),
      platform: PlatformId.tiktok,
      mode: AssistedMode.post,
    );
    final heading = find.text('Set the same in TikTok');
    await tester.scrollUntilVisible(heading, 100);

    expect(
      tester.getTopLeft(heading).dx,
      tester.getTopLeft(find.text('Who can see this video')).dx,
    );
  });

  testWidgets('G2 elsewhere has no TikTok settings', (tester) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.studioTour),
      ),
      platform: PlatformId.instagram,
      mode: AssistedMode.post,
    );

    expect(find.text('Set the same in TikTok'), findsNothing);
  });

  testWidgets('Open goes to the cubit, which hands the video over', (
    tester,
  ) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.behindTheDesk),
      ),
      platform: PlatformId.instagram,
      mode: AssistedMode.post,
    );

    // The caption goes to the clipboard first.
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

    await tester.tap(find.text('Open Instagram'));
    await tester.pump();

    verify(() => cubit.openTapped()).called(1);
  });

  testWidgets('G3 without a link: the creator finds the video', (tester) async {
    // Posted by the creator (assisted): pushIt has no link to the video.
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.behindTheDesk),
      ),
      platform: PlatformId.instagram,
      mode: AssistedMode.delete,
    );

    expect(
      find.text('Instagram opens: find the video on your profile'),
      findsOneWidget,
    );
    expect(find.text('Instagram opens on this video'), findsNothing);
  });

  testWidgets('I posted it and Remind me go to the cubit', (tester) async {
    await pump(
      tester,
      AssistedState(
        status: ViewStatus.ready,
        post: _fixture(FixtureIds.behindTheDesk),
      ),
      platform: PlatformId.instagram,
      mode: AssistedMode.post,
    );
    await tester.tap(find.text('I posted it'));
    verify(() => cubit.confirmTapped()).called(1);
    await tester.tap(find.text('Remind me in 30 min'));
    verify(() => cubit.remindTapped()).called(1);
  });
}
