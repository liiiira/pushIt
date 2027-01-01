import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/drafts_cubit.dart';
import 'package:pushit/features/composer/presentation/cubit/pick_video_cubit.dart';

class _MockMedia extends Mock implements MediaRepository;

class _MockPosts extends Mock implements PostsRepository;

const _items = [
  GalleryItem(
    id: 'g1',
    uri: 'content://media/g1',
    fileName: 'a.mp4',
    duration: Duration(seconds: 10),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
  ),
  GalleryItem(
    id: 'g2',
    uri: 'content://media/g2',
    fileName: 'b.mp4',
    duration: Duration(seconds: 20),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
  ),
];

Post _post(String id, {required bool isDraft}) => Post(
  id: id,
  video: const VideoAsset(
    id: 'v',
    fileName: 'v.mp4',
    duration: Duration(seconds: 10),
    sizeBytes: 1,
    width: 1080,
    height: 1920,
  ),
  caption: id,
  isDraft: isDraft,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  late _MockMedia media; // fresh for each test
  late _MockPosts posts; // fresh for each test

  setUp(() {
    media = _MockMedia();
    posts = _MockPosts();
  });

  group('PickVideoCubit', () {
    blocTest<PickVideoCubit, PickVideoState>(
      'chooseTapped opens the picker and hands over the chosen video',
      setUp: () =>
          when(() => media.pickVideo()).thenAnswer((_) async => _items[0]),
      build: () => PickVideoCubit(media: media),
      act: (cubit) => cubit.chooseTapped(),
      expect: () => [
        const PickVideoState(isPicking: true),
        PickVideoState(picked: _items[0]),
      ],
    );

    blocTest<PickVideoCubit, PickVideoState>(
      'closing the picker without choosing leaves D1 as it was',
      setUp: () => when(() => media.pickVideo()).thenAnswer((_) async => null),
      build: () => PickVideoCubit(media: media),
      act: (cubit) => cubit.chooseTapped(),
      expect: () => [
        const PickVideoState(isPicking: true),
        const PickVideoState(),
      ],
    );

    blocTest<PickVideoCubit, PickVideoState>(
      'a failure is shown, and cleared by the next try',
      setUp: () =>
          when(() => media.pickVideo()).thenThrow(const UnknownFailure()),
      build: () => PickVideoCubit(media: media),
      seed: () => const PickVideoState(failure: NetworkFailure()),
      act: (cubit) => cubit.chooseTapped(),
      expect: () => [
        const PickVideoState(isPicking: true),
        const PickVideoState(failure: UnknownFailure()),
      ],
    );

    test('a second tap while the picker is open is ignored', () async {
      final done = Completer<GalleryItem?>();
      when(() => media.pickVideo()).thenAnswer((_) => done.future);
      final cubit = PickVideoCubit(media: media);

      unawaited(cubit.chooseTapped());
      unawaited(cubit.chooseTapped());
      done.complete(null);
      await pumpEventQueue();

      verify(() => media.pickVideo()).called(1);
      await cubit.close();
    });

    test('leaving while the picker is open emits nothing more', () async {
      final done = Completer<GalleryItem?>();
      when(() => media.pickVideo()).thenAnswer((_) => done.future);
      final cubit = PickVideoCubit(media: media);
      unawaited(cubit.chooseTapped());
      await cubit.close();
      done.complete(_items[0]);
      await pumpEventQueue();
    });

    blocTest<PickVideoCubit, PickVideoState>(
      'pickHandled forgets the video; tabChanged switches tabs',
      build: () => PickVideoCubit(media: media),
      seed: () => PickVideoState(picked: _items[0]),
      act: (cubit) => cubit
        ..pickHandled()
        ..tabChanged(PickVideoTab.drafts),
      expect: () => [
        const PickVideoState(),
        const PickVideoState(tab: PickVideoTab.drafts),
      ],
    );
  });

  group('DraftsCubit', () {
    late StreamController<List<Post>> all; // fresh for each test

    setUp(() {
      all = StreamController();
      when(() => posts.watchPosts()).thenAnswer((_) => all.stream);
    });

    // close() only completes once a listener got the done event.
    tearDown(() => unawaited(all.close()));

    final draft = _post('d1', isDraft: true);
    final scheduled = _post('p1', isDraft: false);

    blocTest<DraftsCubit, DraftsState>(
      'lists drafts only',
      build: () => DraftsCubit(posts: posts),
      act: (cubit) async {
        cubit.started();
        all.add([scheduled, draft]);
      },
      expect: () => [
        const DraftsState(status: ViewStatus.loading),
        DraftsState(status: ViewStatus.ready, drafts: [draft]),
      ],
    );

    blocTest<DraftsCubit, DraftsState>(
      'no drafts is empty',
      build: () => DraftsCubit(posts: posts),
      act: (cubit) async {
        cubit.started();
        all.add([scheduled]);
      },
      skip: 1,
      expect: () => [const DraftsState(status: ViewStatus.empty)],
    );

    blocTest<DraftsCubit, DraftsState>(
      'discardTapped discards the draft',
      setUp: () =>
          when(() => posts.discardDraft('d1')).thenAnswer((_) async {}),
      build: () => DraftsCubit(posts: posts),
      act: (cubit) async => expect(await cubit.discardTapped('d1'), isTrue),
      verify: (_) => verify(() => posts.discardDraft('d1')).called(1),
    );

    blocTest<DraftsCubit, DraftsState>(
      'a discard that fails says so, until shown',
      setUp: () =>
          when(() => posts.discardDraft('d1'))
              .thenThrow(const NetworkFailure()),
      build: () => DraftsCubit(posts: posts),
      act: (cubit) async {
        expect(await cubit.discardTapped('d1'), isFalse);
        cubit.actionFailureShown();
      },
      expect: () => [
        const DraftsState(actionFailure: NetworkFailure()),
        const DraftsState(),
      ],
    );
  });
}
