import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/library/presentation/cubit/delete_confirm_cubit.dart';
import 'package:pushit/features/library/presentation/cubit/delete_result_cubit.dart';

class _MockPosts extends Mock implements PostsRepository;

class _MockAccounts extends Mock implements AccountsRepository;

const _account = ConnectedAccount(
  id: 'a1',
  platform: PlatformId.youtube,
  handle: '',
  label: 'YouTube',
  accountType: '',
  mode: AccountMode.assisted,
  health: AccountHealth.connected,
);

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
  caption: 'Morning b-roll',
  targets: const [
    PostTarget(platform: PlatformId.youtube, status: TargetStatus.published),
  ],
  isDraft: false,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _pending = [
  DeletionStep(
    platform: PlatformId.youtube,
    method: DeleteMethod.automatic,
    outcome: DeletionOutcome.pending,
  ),
];

const _failed = [
  DeletionStep(
    platform: PlatformId.youtube,
    method: DeleteMethod.automatic,
    outcome: DeletionOutcome.failed,
  ),
];

const _removed = [
  DeletionStep(
    platform: PlatformId.youtube,
    method: DeleteMethod.automatic,
    outcome: DeletionOutcome.removed,
  ),
];

void main() {
  late _MockPosts posts; // fresh for each test

  setUp(() => posts = _MockPosts());

  group('DeleteConfirmCubit', () {
    late _MockAccounts accounts; // fresh for each test

    setUp(() {
      accounts = _MockAccounts();
      when(() => accounts.watchAccounts())
          .thenAnswer((_) => const Stream.empty());
    });

    blocTest<DeleteConfirmCubit, DeleteConfirmState>(
      'loads the accounts too',
      setUp: () {
        when(() => posts.watchPost('p1'))
            .thenAnswer((_) => Stream.value(_post));
        when(() => accounts.watchAccounts())
            .thenAnswer((_) => Stream.value(const [_account]));
      },
      build: () =>
          DeleteConfirmCubit(postId: 'p1', posts: posts, accounts: accounts),
      act: (cubit) => cubit.started(),
      verify: (cubit) {
        expect(cubit.state.post, _post);
        expect(cubit.state.accounts, const [_account]);
      },
    );

    blocTest<DeleteConfirmCubit, DeleteConfirmState>(
      'loads the post once and ignores later updates',
      setUp: () => when(() => posts.watchPost('p1')).thenAnswer(
        (_) => Stream.fromIterable([_post, _post.copyWith(caption: 'Later.')]),
      ),
      build: () =>
          DeleteConfirmCubit(postId: 'p1', posts: posts, accounts: accounts),
      act: (cubit) => cubit.started(),
      expect: () => [
        const DeleteConfirmState(status: ViewStatus.loading),
        DeleteConfirmState(status: ViewStatus.ready, post: _post),
      ],
    );

    blocTest<DeleteConfirmCubit, DeleteConfirmState>(
      'the post shows even when the accounts do not load',
      setUp: () {
        when(() => posts.watchPost('p1'))
            .thenAnswer((_) => Stream.value(_post));
        when(() => accounts.watchAccounts())
            .thenAnswer((_) => Stream.error(const NetworkFailure()));
      },
      build: () =>
          DeleteConfirmCubit(postId: 'p1', posts: posts, accounts: accounts),
      act: (cubit) => cubit.started(),
      skip: 1,
      expect: () => [DeleteConfirmState(status: ViewStatus.ready, post: _post)],
    );

    blocTest<DeleteConfirmCubit, DeleteConfirmState>(
      'a missing post is a failure',
      setUp: () =>
          when(() => posts.watchPost('p1'))
              .thenAnswer((_) => Stream.error(const NotFoundFailure())),
      build: () =>
          DeleteConfirmCubit(postId: 'p1', posts: posts, accounts: accounts),
      act: (cubit) => cubit.started(),
      skip: 1,
      expect: () => [
        const DeleteConfirmState(
          status: ViewStatus.failure,
          failure: NotFoundFailure(),
        ),
      ],
    );
  });

  group('DeleteResultCubit', () {
    late StreamController<List<DeletionStep>> steps; // fresh for each test

    setUp(() {
      steps = StreamController();
      when(() => posts.deleteEverywhere('p1')).thenAnswer((_) => steps.stream);
    });

    // close() only completes once a listener got the done event.
    tearDown(() => unawaited(steps.close()));

    blocTest<DeleteResultCubit, DeleteResultState>(
      'follows the deletion step by step',
      build: () => DeleteResultCubit(postId: 'p1', posts: posts),
      act: (cubit) async {
        cubit.started();
        steps
          ..add(_pending)
          ..add(_removed);
      },
      expect: () => [
        const DeleteResultState(status: ViewStatus.loading),
        const DeleteResultState(status: ViewStatus.ready, steps: _pending),
        const DeleteResultState(status: ViewStatus.ready, steps: _removed),
      ],
    );

    blocTest<DeleteResultCubit, DeleteResultState>(
      'retryTapped starts the deletion again',
      build: () => DeleteResultCubit(postId: 'p1', posts: posts),
      seed: () =>
          const DeleteResultState(status: ViewStatus.ready, steps: _failed),
      act: (cubit) async {
        cubit.retryTapped();
        steps.add(_removed);
      },
      expect: () => [
        const DeleteResultState(status: ViewStatus.ready, steps: _removed),
      ],
      verify: (_) => verify(() => posts.deleteEverywhere('p1')).called(1),
    );

    blocTest<DeleteResultCubit, DeleteResultState>(
      'a stream error is a failure',
      build: () => DeleteResultCubit(postId: 'p1', posts: posts),
      act: (cubit) async {
        cubit.started();
        steps.addError(const NotFoundFailure());
      },
      skip: 1,
      expect: () => [
        const DeleteResultState(
          status: ViewStatus.failure,
          failure: NotFoundFailure(),
        ),
      ],
    );
  });
}
