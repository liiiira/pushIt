import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/presentation/cubit/assisted_cubit.dart';
import 'package:pushit/features/assisted/presentation/pages/assisted_entry.dart';

class _MockPosts extends Mock implements PostsRepository;

class _MockVideos extends Mock implements AssistedVideoRepository;

final Post _post = Post(
  id: 'p1',
  video: const VideoAsset(
    id: 'v',
    fileName: 'v.mp4',
    duration: Duration(seconds: 52),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
  ),
  caption: 'Behind the desk',
  targets: const [
    PostTarget(platform: PlatformId.instagram, status: TargetStatus.scheduled),
  ],
  isDraft: false,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  late _MockPosts posts; // fresh for each test
  late _MockVideos videos;

  setUpAll(() => registerFallbackValue(PlatformId.instagram));

  setUp(() {
    posts = _MockPosts();
    videos = _MockVideos();
    when(() => posts.watchPost('p1')).thenAnswer((_) => Stream.value(_post));
    when(() => videos.has(any())).thenAnswer((_) async => false);
    when(
      () => videos.open(
        any(),
        videoId: any(named: 'videoId'),
        caption: any(named: 'caption'),
      ),
    ).thenAnswer((_) async => OpenedWith.platformHome);
  });

  AssistedCubit build({
    PlatformId? platform = PlatformId.instagram,
    AssistedMode mode = AssistedMode.post,
  }) => AssistedCubit(
    postId: 'p1',
    platform: platform,
    mode: mode,
    posts: posts,
    videos: videos,
  );

  final ready = AssistedState(status: ViewStatus.ready, post: _post);

  blocTest<AssistedCubit, AssistedState>(
    'started loads the post',
    build: build,
    act: (cubit) => cubit.started(),
    expect: () => [const AssistedState(status: ViewStatus.loading), ready],
  );

  blocTest<AssistedCubit, AssistedState>(
    'started loads the post once and ignores later updates',
    setUp: () => when(() => posts.watchPost('p1')).thenAnswer(
      (_) => Stream.fromIterable([_post, _post.copyWith(caption: 'Later.')]),
    ),
    build: build,
    act: (cubit) => cubit.started(),
    expect: () => [const AssistedState(status: ViewStatus.loading), ready],
  );

  blocTest<AssistedCubit, AssistedState>(
    'an unknown platform cannot be helped with',
    build: () => build(platform: null),
    act: (cubit) => cubit.started(),
    expect: () => [
      const AssistedState(
        status: ViewStatus.failure,
        failure: NotFoundFailure(),
      ),
    ],
  );

  blocTest<AssistedCubit, AssistedState>(
    'a video kept on this phone is said so',
    setUp: () => when(() => videos.has('v')).thenAnswer((_) async => true),
    build: build,
    act: (cubit) => cubit.started(),
    expect: () => [
      const AssistedState(status: ViewStatus.loading),
      ready,
      ready.copyWith(hasVideoOnPhone: true),
    ],
  );

  blocTest<AssistedCubit, AssistedState>(
    'openTapped hands the video to the platform, then ticks two steps',
    build: build,
    seed: () => ready,
    act: (cubit) => cubit.openTapped(),
    expect: () => [
      ready.copyWith(ticked: {0, 1}),
    ],
    verify: (_) => verify(
      () => videos.open(
        PlatformId.instagram,
        videoId: 'v',
        caption: 'Behind the desk',
      ),
    ).called(1),
  );

  blocTest<AssistedCubit, AssistedState>(
    "in G3 without the video's link, openTapped opens the platform's app",
    build: () => build(mode: AssistedMode.delete),
    seed: () => ready,
    act: (cubit) => cubit.openTapped(),
    expect: () => [
      ready.copyWith(ticked: {0}),
    ],
    verify: (_) => verify(() => videos.open(PlatformId.instagram)).called(1),
  );

  final withLink = _post.copyWith(
    targets: [
      PostTarget(
        platform: PlatformId.instagram,
        status: TargetStatus.published,
        url: Uri.parse('https://www.instagram.com/reel/1'),
      ),
    ],
  );

  blocTest<AssistedCubit, AssistedState>(
    'in G3 with the link, openTapped only ticks: the view opens the page',
    build: () => build(mode: AssistedMode.delete),
    seed: () => ready.copyWith(post: () => withLink),
    act: (cubit) => cubit.openTapped(),
    expect: () => [
      ready.copyWith(post: () => withLink, ticked: {0}),
    ],
    verify: (_) => verifyNever(
      () => videos.open(
        any(),
        videoId: any(named: 'videoId'),
        caption: any(named: 'caption'),
      ),
    ),
  );

  blocTest<AssistedCubit, AssistedState>(
    'a hand-off that fails still ticks: the steps stay on screen',
    setUp: () => when(
      () => videos.open(
        any(),
        videoId: any(named: 'videoId'),
        caption: any(named: 'caption'),
      ),
    ).thenThrow(StateError('no app')),
    build: build,
    seed: () => ready,
    act: (cubit) => cubit.openTapped(),
    expect: () => [
      ready.copyWith(ticked: {0, 1}),
    ],
  );

  blocTest<AssistedCubit, AssistedState>(
    'stepToggled ticks and unticks a step',
    build: build,
    seed: () => ready,
    act: (cubit) => cubit
      ..stepToggled(2)
      ..stepToggled(2),
    expect: () => [
      ready.copyWith(ticked: {2}),
      ready,
    ],
  );

  blocTest<AssistedCubit, AssistedState>(
    'confirmTapped tells pushIt it is done',
    setUp: () =>
        when(() => posts.confirmAssisted('p1', PlatformId.instagram))
            .thenAnswer((_) async {}),
    build: build,
    seed: () => ready,
    act: (cubit) => cubit.confirmTapped(),
    expect: () => [ready.copyWith(outcome: AssistedOutcome.done)],
  );

  blocTest<AssistedCubit, AssistedState>(
    'remindTapped snoozes for 30 minutes',
    setUp: () => when(
      () => posts.snoozeAssisted(
        'p1',
        PlatformId.instagram,
        const Duration(minutes: 30),
      ),
    ).thenAnswer((_) async {}),
    build: build,
    seed: () => ready,
    act: (cubit) => cubit.remindTapped(),
    expect: () => [ready.copyWith(outcome: AssistedOutcome.snoozed)],
  );

  blocTest<AssistedCubit, AssistedState>(
    'a failed confirm is reported',
    setUp: () =>
        when(() => posts.confirmAssisted('p1', PlatformId.instagram))
            .thenThrow(const ValidationFailure()),
    build: build,
    seed: () => ready,
    act: (cubit) => cubit.confirmTapped(),
    expect: () => [
      ready.copyWith(actionFailure: () => const ValidationFailure()),
    ],
  );

  test('opened from the notification, the done steps start ticked', () {
    final cubit = AssistedCubit(
      postId: 'p1',
      platform: PlatformId.instagram,
      mode: AssistedMode.post,
      posts: posts,
      videos: videos,
      entry: const AssistedEntry(isCaptionCopied: true, isAppOpened: true),
    );
    addTearDown(cubit.close);
    expect(cubit.state.ticked, {0, 1});
  });

  test('leaving before "I posted it" completes emits nothing more', () async {
    final done = Completer<void>();
    when(() => posts.confirmAssisted('p1', PlatformId.instagram))
        .thenAnswer((_) => done.future);
    final cubit = build();
    final confirming = cubit.confirmTapped();
    await cubit.close();
    done.complete();
    await expectLater(confirming, completes);
  });
}
