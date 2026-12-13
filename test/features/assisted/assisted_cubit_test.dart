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

  setUpAll(() {
    registerFallbackValue(PlatformId.instagram);
    registerFallbackValue(Uri());
  });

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
    when(() => videos.openPage(any(), any())).thenAnswer((_) async {});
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

  group('while open, G2 follows the post', () {
    late StreamController<Post> post; // fresh for each test
    final waiting = _post.copyWith(
      targets: const [
        PostTarget(
          platform: PlatformId.instagram,
          status: TargetStatus.awaitingUser,
        ),
      ],
    );
    final posted = _post.copyWith(
      targets: const [
        PostTarget(
          platform: PlatformId.instagram,
          status: TargetStatus.published,
        ),
      ],
    );

    setUp(() {
      post = StreamController();
      when(() => posts.watchPost('p1')).thenAnswer((_) => post.stream);
    });
    tearDown(() => unawaited(post.close()));

    blocTest<AssistedCubit, AssistedState>(
      'a change to the post shows, and the video is looked for once',
      build: build,
      act: (cubit) async {
        cubit.started();
        post.add(waiting);
        await Future<void>.delayed(Duration.zero);
        post.add(waiting.copyWith(caption: 'Later.'));
      },
      expect: () => [
        const AssistedState(status: ViewStatus.loading),
        AssistedState(status: ViewStatus.ready, post: waiting),
        AssistedState(
          status: ViewStatus.ready,
          post: waiting.copyWith(caption: 'Later.'),
        ),
      ],
      verify: (_) => verify(() => videos.has('v')).called(1),
    );

    blocTest<AssistedCubit, AssistedState>(
      'posted from another phone: nothing to do here any more',
      build: build,
      act: (cubit) async {
        cubit.started();
        post.add(waiting);
        await Future<void>.delayed(Duration.zero);
        post.add(posted);
      },
      skip: 2,
      expect: () => [
        AssistedState(
          status: ViewStatus.failure,
          post: waiting,
          failure: const NotFoundFailure(),
        ),
      ],
    );

    blocTest<AssistedCubit, AssistedState>(
      'its own "I posted it" is not overtaken by the post it changes',
      setUp: () =>
          when(() => posts.confirmAssisted('p1', any()))
              .thenAnswer((_) async => post.add(posted)),
      build: build,
      act: (cubit) async {
        cubit.started();
        post.add(waiting);
        await Future<void>.delayed(Duration.zero);
        await cubit.confirmTapped();
        await Future<void>.delayed(Duration.zero);
      },
      skip: 2,
      expect: () => [
        AssistedState(
          status: ViewStatus.ready,
          post: waiting,
          outcome: AssistedOutcome.done,
        ),
      ],
    );

    blocTest<AssistedCubit, AssistedState>(
      'its own "I deleted it" is not overtaken by the post going',
      setUp: () =>
          when(() => posts.confirmAssisted('p1', any()))
              .thenAnswer((_) async => post.addError(const NotFoundFailure())),
      build: () => build(mode: AssistedMode.delete),
      act: (cubit) async {
        cubit.started();
        post.add(waiting);
        await Future<void>.delayed(Duration.zero);
        await cubit.confirmTapped();
        await Future<void>.delayed(Duration.zero);
        post.addError(const NotFoundFailure()); // after it, before it leaves
        await Future<void>.delayed(Duration.zero);
      },
      skip: 2,
      expect: () => [
        AssistedState(
          status: ViewStatus.ready,
          post: waiting,
          outcome: AssistedOutcome.done,
        ),
      ],
    );

    blocTest<AssistedCubit, AssistedState>(
      'a refresh that fails keeps the post on screen',
      build: build,
      act: (cubit) async {
        cubit.started();
        post.add(waiting);
        await Future<void>.delayed(Duration.zero);
        post.addError(const NetworkFailure());
      },
      skip: 1,
      expect: () => [AssistedState(status: ViewStatus.ready, post: waiting)],
    );

    blocTest<AssistedCubit, AssistedState>(
      'a post deleted meanwhile: nothing to do here any more',
      build: () => build(mode: AssistedMode.delete),
      act: (cubit) async {
        cubit.started();
        post.add(waiting);
        await Future<void>.delayed(Duration.zero);
        post.addError(const NotFoundFailure());
      },
      skip: 2,
      expect: () => [
        AssistedState(
          status: ViewStatus.failure,
          post: waiting,
          failure: const NotFoundFailure(),
        ),
      ],
    );
  });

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
    "in G3 with the link, openTapped opens it in the platform's app",
    build: () => build(mode: AssistedMode.delete),
    seed: () => ready.copyWith(post: () => withLink),
    act: (cubit) => cubit.openTapped(),
    expect: () => [
      ready.copyWith(post: () => withLink, ticked: {0}),
    ],
    verify: (_) {
      verify(
        () => videos.openPage(
          PlatformId.instagram,
          Uri.parse('https://www.instagram.com/reel/1'),
        ),
      ).called(1);
      verifyNever(
        () => videos.open(
          any(),
          videoId: any(named: 'videoId'),
          caption: any(named: 'caption'),
        ),
      );
    },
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
