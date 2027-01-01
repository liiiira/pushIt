import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/domain/draft_autosave.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockMedia extends Mock implements MediaRepository;

class _MockPosts extends Mock implements PostsRepository;

class _MockAccounts extends Mock implements AccountsRepository;

class _MockSubscription extends Mock implements SubscriptionRepository;

const _video = VideoAsset(
  id: 'video-g1',
  fileName: 'studio_tour_p2.mp4',
  duration: Duration(minutes: 1, seconds: 42),
  sizeBytes: 300,
  width: 1080,
  height: 1920,
);

const _item = GalleryItem(
  id: 'g1',
  uri: 'content://media/g1',
  fileName: 'studio_tour_p2.mp4',
  duration: Duration(minutes: 1, seconds: 42),
  sizeBytes: 300,
  width: 1080,
  height: 1920,
);

Post _post(String id, {String caption = '', bool isDraft = true}) => Post(
  id: id,
  video: _video,
  caption: caption,
  isDraft: isDraft,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// `testWidgets` for its clock: `tester.pump` moves the timers on.
void main() {
  late _MockPosts posts; // fresh for each test
  late List<(String, String?)> saves; // caption and draft id of each save
  late Future<Post> Function(String? draftId) answer; // set by each test

  setUpAll(() => registerFallbackValue(const PostDraft()));

  setUp(() {
    posts = _MockPosts();
    saves = [];
    answer = (id) async => _post(id ?? 'draft-1');
    when(() => posts.saveDraft(any(), draftId: any(named: 'draftId')))
        .thenAnswer((call) {
          final draft = call.positionalArguments.single as PostDraft;
          final id = call.namedArguments[#draftId] as String?;
          saves.add((draft.caption, id));
          return answer(id);
        });
  });

  /// A composer whose video is uploaded and saved, with nothing written.
  Future<ComposerCubit> composing(WidgetTester tester) async {
    final media = _MockMedia();
    when(() => media.upload('g1'))
        .thenAnswer((_) => Stream.value(const Uploaded(_video)));
    final cubit = ComposerCubit(
      media: media,
      connectivity: const AlwaysOnline(),
      posts: posts,
      accounts: _MockAccounts(),
      subscription: _MockSubscription(),
    )..uploadStarted(_item);
    await tester.pump();
    await tester.pump(DraftAutosave.pause);
    expect(saves, [('', null)], reason: 'the video alone is a draft');
    saves.clear();
    return cubit;
  }

  Future<void> leave(WidgetTester tester, ComposerCubit cubit) async {
    await tester.runAsync(cubit.close);
    expect(cubit.isClosed, isTrue);
    await tester.pump();
  }

  testWidgets('what the creator writes is saved as they go', (tester) async {
    final cubit = await composing(tester);
    expect(cubit.state.draftId, 'draft-1');

    cubit.captionChanged('Hey');
    await tester.pump(DraftAutosave.pause);
    expect(saves, [('Hey', 'draft-1')]);

    expect(await cubit.closeTapped(), isTrue);
    await leave(tester, cubit);
    expect(saves, hasLength(1), reason: 'nothing changed since');
  });

  testWidgets('Android hiding the app saves at once', (tester) async {
    final cubit = await composing(tester);
    cubit
      ..captionChanged('Hey')
      ..appHidden();
    await tester.pump();

    expect(saves, [('Hey', 'draft-1')]);
    await leave(tester, cubit);
  });

  testWidgets('leaving any other way than × saves too', (tester) async {
    final cubit = await composing(tester);
    cubit.captionChanged('Hey');
    await leave(tester, cubit);

    expect(saves, [('Hey', 'draft-1')]);
  });

  testWidgets('a resumed draft is sent only once changed', (tester) async {
    final cubit = await composing(tester);
    cubit.draftResumed(_post('draft-7', caption: 'Hi'));
    await tester.pump(DraftAutosave.pause);
    expect(saves, isEmpty);

    cubit.captionChanged('Hi there');
    await tester.pump(DraftAutosave.pause);
    expect(saves, [('Hi there', 'draft-7')]);
    await leave(tester, cubit);
  });

  testWidgets('resuming a draft saves the post left behind', (tester) async {
    final cubit = await composing(tester);
    final slow = Completer<Post>();
    answer = (_) => slow.future;
    cubit
      ..captionChanged('Hey')
      ..draftResumed(_post('draft-7', caption: 'Hi'));
    await tester.pump();
    expect(saves, [('Hey', 'draft-1')]);

    slow.complete(_post('draft-1'));
    await tester.pump();
    expect(cubit.state.draftId, 'draft-7', reason: 'not the one just saved');
    await leave(tester, cubit);
  });

  testWidgets('resuming the post being written keeps its last words', (
    tester,
  ) async {
    final cubit = await composing(tester);
    cubit
      ..captionChanged('Hey')
      ..draftResumed(_post('draft-1'));

    expect(cubit.state.draft.caption, 'Hey');
    await leave(tester, cubit);
  });

  testWidgets('a discarded draft is not saved again', (tester) async {
    final cubit = await composing(tester);
    cubit.captionChanged('Hey');
    expect(cubit.draftDiscarded('draft-9'), isFalse, reason: 'another draft');
    expect(cubit.state.draft.caption, 'Hey');

    expect(cubit.draftDiscarded('draft-1'), isTrue);
    expect(cubit.state.draft, const PostDraft());
    expect(await cubit.closeTapped(), isFalse);
    await leave(tester, cubit);
    expect(saves, isEmpty);
  });

  group('scheduling', () {
    /// Completes the answer to `schedule`. Made in the test itself, not in
    /// `setUp`, to run on its clock.
    Completer<Post> schedulingAnswer() {
      final scheduling = Completer<Post>();
      when(() => posts.schedule(any(), draftId: any(named: 'draftId')))
          .thenAnswer((_) => scheduling.future);
      return scheduling;
    }

    testWidgets('waits for the save under way, then replaces the draft', (
      tester,
    ) async {
      final scheduling = schedulingAnswer();
      final cubit = await composing(tester);
      cubit.draftDiscarded('draft-1');
      final slow = Completer<Post>();
      answer = (_) => slow.future;
      cubit.uploadStarted(_item);
      await tester.pump();
      await tester.pump(DraftAutosave.pause);
      unawaited(cubit.scheduleTapped());
      await tester.pump();
      verifyNever(() => posts.schedule(any(), draftId: any(named: 'draftId')));

      slow.complete(_post('draft-2'));
      await tester.pump();
      verify(() => posts.schedule(any(), draftId: 'draft-2')).called(1);
      scheduling.complete(_post('post-1', isDraft: false));
      await tester.pump();
      saves.clear();
      cubit.appHidden();
      await tester.pump(DraftAutosave.retryAfter);
      await leave(tester, cubit);
      expect(saves, isEmpty, reason: 'it is no longer a draft');
    });

    testWidgets('saves nothing meanwhile, and goes on once refused', (
      tester,
    ) async {
      final scheduling = schedulingAnswer();
      final cubit = await composing(tester);
      cubit.captionChanged('Hey');
      unawaited(cubit.scheduleTapped());
      cubit.appHidden();
      await tester.pump(DraftAutosave.pause);
      expect(await cubit.closeTapped(), isFalse);
      expect(saves, isEmpty);

      scheduling.completeError(const NetworkFailure());
      await tester.pump();
      expect(cubit.state.submission, Submission.failed);
      await tester.pump(DraftAutosave.pause);
      expect(saves, [('Hey', 'draft-1')]);
      await leave(tester, cubit);
    });

    for (final failure in const [LimitReachedFailure(), NetworkFailure()]) {
      testWidgets('left before $failure, the post stays a draft', (
        tester,
      ) async {
        final scheduling = schedulingAnswer();
        final cubit = await composing(tester);
        cubit.captionChanged('Hey');
        unawaited(cubit.scheduleTapped());
        await tester.pump();
        await leave(tester, cubit);
        expect(saves, isEmpty);

        scheduling.completeError(failure);
        await tester.pump();
        expect(saves, [('Hey', 'draft-1')]);
      });
    }
  });
}
