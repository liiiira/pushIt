import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/presentation/cubit/edit_everywhere_cubit.dart';

class _MockPosts extends Mock implements PostsRepository;

final Post _post = Post(
  id: 'p1',
  video: const VideoAsset(
    id: 'v',
    fileName: 'v.mp4',
    duration: Duration(seconds: 38),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
  ),
  givenTitle: 'Morning b-roll',
  caption: 'First light.',
  copies: const [
    PlatformCopy(platform: PlatformId.youtube, text: 'First light.'),
  ],
  targets: const [
    PostTarget(platform: PlatformId.youtube, status: TargetStatus.published),
    PostTarget(platform: PlatformId.tiktok, status: TargetStatus.published),
  ],
  isDraft: false,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _results = [
  EditResult(platform: PlatformId.youtube, outcome: EditOutcome.applied),
  EditResult(platform: PlatformId.tiktok, outcome: EditOutcome.notSupported),
];

void main() {
  late _MockPosts posts; // fresh for each test

  setUp(() {
    posts = _MockPosts();
    when(() => posts.watchPost('p1')).thenAnswer((_) => Stream.value(_post));
  });

  EditEverywhereCubit build() =>
      EditEverywhereCubit(postId: 'p1', posts: posts);

  final ready = EditEverywhereState(
    status: ViewStatus.ready,
    post: _post,
    title: 'Morning b-roll',
    caption: 'First light.',
  );

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    'started fills the fields from the post',
    build: build,
    act: (cubit) => cubit.started(),
    expect: () => [
      const EditEverywhereState(status: ViewStatus.loading),
      ready,
    ],
  );

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    'a later update of the post does not overwrite the fields',
    setUp: () => when(() => posts.watchPost('p1')).thenAnswer(
      (_) => Stream.fromIterable([_post, _post.copyWith(caption: 'Later.')]),
    ),
    build: build,
    act: (cubit) => cubit.started(),
    expect: () => [
      const EditEverywhereState(status: ViewStatus.loading),
      ready,
    ],
  );

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    'a missing post is a failure',
    setUp: () =>
        when(() => posts.watchPost('p1'))
            .thenAnswer((_) => Stream.error(const NotFoundFailure())),
    build: build,
    act: (cubit) => cubit.started(),
    skip: 1,
    expect: () => [
      const EditEverywhereState(
        status: ViewStatus.failure,
        failure: NotFoundFailure(),
      ),
    ],
  );

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    'an untitled post starts with no title, not its first line',
    setUp: () =>
        when(() => posts.watchPost('p1'))
            .thenAnswer((_) => Stream.value(_post.copyWith(givenTitle: ''))),
    build: build,
    act: (cubit) => cubit.started(),
    verify: (cubit) {
      expect(cubit.state.title, '');
      expect(cubit.state.hasChanges, isFalse);
    },
  );

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    "an older post starts from the title in YouTube's copy",
    setUp: () => when(() => posts.watchPost('p1')).thenAnswer(
      (_) => Stream.value(
        _post.copyWith(
          givenTitle: '',
          copies: const [
            PlatformCopy(
              platform: PlatformId.youtube,
              title: 'Old',
              text: 'First light.',
            ),
          ],
        ),
      ),
    ),
    build: build,
    act: (cubit) => cubit.started(),
    verify: (cubit) {
      expect(cubit.state.title, 'Old');
      expect(cubit.state.hasChanges, isFalse);
    },
  );

  test("YouTube needs a title; other platforms don't", () {
    expect(ready.copyWith(title: '  ').canApply, isFalse);
    final tiktokOnly = ready.copyWith(
      post: () => _post.copyWith(
        targets: const [
          PostTarget(
            platform: PlatformId.tiktok,
            status: TargetStatus.published,
          ),
        ],
      ),
    );
    expect(tiktokOnly.copyWith(title: '').canApply, isTrue);
  });

  test('a new title counts on a post no platform can edit', () {
    final assistedOnly = _post.copyWith(
      targets: const [
        PostTarget(platform: PlatformId.tiktok, status: TargetStatus.published),
      ],
    );
    final state = ready.copyWith(post: () => assistedOnly);
    expect(state.canApply, isFalse);
    expect(state.copyWith(title: 'Morning light').canApply, isTrue);
  });

  test('where no platform takes it, the description stays as posted', () {
    final assistedOnly = _post.copyWith(
      targets: const [
        PostTarget(platform: PlatformId.tiktok, status: TargetStatus.published),
      ],
    );
    final state = ready.copyWith(post: () => assistedOnly);
    expect(state.copyWith(caption: 'New').canApply, isFalse);
    expect(
      state.copyWith(title: 'Morning light', caption: 'New').canApply,
      isFalse,
    );
  });

  test('appliedCount counts the platforms the edit reached', () {
    expect(ready.appliedCount, 0);
    expect(ready.copyWith(results: () => _results).appliedCount, 1);
  });

  test('canApply needs a change and a caption', () {
    expect(ready.canApply, isFalse);
    expect(ready.copyWith(title: 'Morning light').canApply, isTrue);
    expect(ready.copyWith(caption: '  ').canApply, isFalse);
    expect(
      ready.copyWith(caption: 'New', isSubmitting: true).canApply,
      isFalse,
    );
  });

  test('a description too long for a platform that takes it waits', () {
    final scheduled = ready.copyWith(
      post: () => _post.copyWith(
        targets: const [
          PostTarget(
            platform: PlatformId.youtube,
            status: TargetStatus.published,
          ),
          PostTarget(
            platform: PlatformId.bluesky,
            status: TargetStatus.scheduled,
          ),
        ],
      ),
    );
    final tooLong = scheduled.copyWith(caption: 'a' * 301);
    expect(tooLong.canApply, isFalse);
    expect(tooLong.captionIssues.single.platform, PlatformId.bluesky);

    // The edit is sent without the spaces around it.
    final fits = scheduled.copyWith(caption: '${'a' * 300}  ');
    expect(fits.captionIssues, isEmpty);
    expect(fits.canApply, isTrue);
  });

  test('a description too long already does not stop a new title', () {
    final before = ready.copyWith(
      post: () => _post.copyWith(
        caption: 'a' * 301,
        targets: const [
          PostTarget(
            platform: PlatformId.bluesky,
            status: TargetStatus.scheduled,
          ),
        ],
      ),
      title: 'Morning light',
      caption: 'a' * 301,
    );
    expect(before.captionIssues, isEmpty);
    expect(before.canApply, isTrue);
  });

  test('a post scheduled without a description can still be edited', () {
    final noDescription = EditEverywhereState(
      status: ViewStatus.ready,
      post: _post.copyWith(caption: ''),
      title: 'Morning b-roll',
    );
    expect(noDescription.copyWith(title: 'Morning light').canApply, isTrue);
    expect(noDescription.copyWith(caption: 'Now with words.').canApply, isTrue);
    // Spaces are no description: nothing to send.
    expect(noDescription.copyWith(caption: '  ').canApply, isFalse);
  });

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    'applyTapped sends only what changed, then reports the results',
    setUp: () => when(
      () => posts.editEverywhere(
        'p1',
        title: any(named: 'title'),
        caption: any(named: 'caption'),
      ),
    ).thenAnswer((_) async => _results),
    build: build,
    seed: () => ready,
    act: (cubit) async {
      cubit.captionChanged('New caption');
      await cubit.applyTapped();
    },
    expect: () => [
      ready.copyWith(caption: 'New caption'),
      ready.copyWith(caption: 'New caption', isSubmitting: true),
      ready.copyWith(caption: 'New caption', results: () => _results),
    ],
    verify: (_) =>
        verify(() => posts.editEverywhere('p1', caption: 'New caption'))
            .called(1),
  );

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    'a failed apply is reported and the fields kept',
    setUp: () => when(
      () => posts.editEverywhere(
        'p1',
        title: any(named: 'title'),
        caption: any(named: 'caption'),
      ),
    ).thenThrow(const NetworkFailure()),
    build: build,
    seed: () => ready.copyWith(title: 'Morning light'),
    act: (cubit) => cubit.applyTapped(),
    expect: () => [
      ready.copyWith(title: 'Morning light', isSubmitting: true),
      ready.copyWith(
        title: 'Morning light',
        actionFailure: () => const NetworkFailure(),
      ),
    ],
  );

  blocTest<EditEverywhereCubit, EditEverywhereState>(
    'applyTapped does nothing when nothing changed',
    build: build,
    seed: () => ready,
    act: (cubit) => cubit.applyTapped(),
    expect: () => <EditEverywhereState>[],
  );

  test('leaving while the edit applies emits nothing more', () async {
    final done = Completer<List<EditResult>>();
    when(
      () => posts.editEverywhere(
        'p1',
        title: any(named: 'title'),
        caption: any(named: 'caption'),
      ),
    ).thenAnswer((_) => done.future);
    final cubit = build()..started();
    await pumpEventQueue();
    cubit.captionChanged('New light.');
    final applying = cubit.applyTapped();
    await cubit.close();
    done.complete(_results);
    await expectLater(applying, completes);
  });
}
