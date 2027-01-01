import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/domain/draft_autosave.dart';

class _MockPosts extends Mock implements PostsRepository;

const _video = VideoAsset(
  id: 'video-g1',
  fileName: 'studio_tour_p2.mp4',
  duration: Duration(minutes: 1, seconds: 42),
  sizeBytes: 300,
  width: 1080,
  height: 1920,
);

PostDraft _draft(String caption) => PostDraft(video: _video, caption: caption);

Post _post(String id) => Post(
  id: id,
  video: _video,
  caption: '',
  isDraft: true,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// `testWidgets` for its clock: `tester.pump` moves the timers on.
void main() {
  late _MockPosts posts; // fresh for each test
  late List<(String, String?)> saves; // caption and draft id of each save
  late List<String> ids; // what onSaved told, fresh for each test

  setUpAll(() => registerFallbackValue(const PostDraft()));

  /// Made in the test itself, not in `setUp`, to run on its clock.
  DraftAutosave autosaveOf({String? draftId, PostDraft? saved}) =>
      DraftAutosave(
        posts: posts,
        onSaved: ids.add,
        draftId: draftId,
        saved: saved,
      );

  /// Every save asks [answer], given the draft id it was sent with.
  void answerWith(Future<Post> Function(String? draftId) answer) =>
      when(() => posts.saveDraft(any(), draftId: any(named: 'draftId')))
          .thenAnswer((call) {
            final draft = call.positionalArguments.single as PostDraft;
            final id = call.namedArguments[#draftId] as String?;
            saves.add((draft.caption, id));
            return answer(id);
          });

  setUp(() {
    posts = _MockPosts();
    saves = [];
    ids = [];
    answerWith((id) async => _post(id ?? 'draft-1'));
  });

  testWidgets('saves once the creator pauses, not at each key', (tester) async {
    final autosave = autosaveOf();
    for (final text in ['H', 'He', 'Hey']) {
      autosave.changed(_draft(text));
      await tester.pump(DraftAutosave.pause ~/ 2);
    }
    expect(saves, isEmpty);

    await tester.pump(DraftAutosave.pause);
    expect(saves, [('Hey', null)]);
    expect(ids, ['draft-1']);

    autosave.changed(_draft('Hey you'));
    await tester.pump(DraftAutosave.pause);
    expect(saves.last, ('Hey you', 'draft-1'), reason: 'the same draft');
  });

  testWidgets('without a video there is no draft to save', (tester) async {
    final autosave = autosaveOf()..changed(const PostDraft(caption: 'Hey'));
    await tester.pump(DraftAutosave.pause);

    expect(await autosave.saveNow(), isFalse);
    expect(saves, isEmpty);
  });

  testWidgets('what is saved already is not sent again', (tester) async {
    final autosave = autosaveOf()..changed(_draft('Hey'));
    expect(await autosave.saveNow(), isTrue);
    expect(await autosave.saveNow(), isTrue);
    autosave
      ..changed(_draft('Hey you'))
      ..changed(_draft('Hey'));
    await tester.pump(DraftAutosave.pause);

    expect(saves, hasLength(1));
  });

  testWidgets('a resumed draft starts as saved', (tester) async {
    final autosave = autosaveOf(draftId: 'draft-7', saved: _draft('Hey'))
      ..changed(_draft('Hey'));
    await tester.pump(DraftAutosave.pause);
    expect(saves, isEmpty);

    autosave.changed(_draft('Hey you'));
    await tester.pump(DraftAutosave.pause);
    expect(saves, [('Hey you', 'draft-7')]);
  });

  testWidgets('two saves never make two drafts', (tester) async {
    final autosave = autosaveOf();
    final first = Completer<Post>();
    answerWith((id) => id == null ? first.future : Future.syncValue(_post(id)));
    autosave.changed(_draft('Hey'));
    await tester.pump(DraftAutosave.pause);

    autosave.changed(_draft('Hey you'));
    final closing = autosave.saveNow();
    await tester.pump();
    expect(saves, hasLength(1), reason: 'the second waits for the first');

    first.complete(_post('draft-1'));
    expect(await closing, isTrue);
    expect(saves, [('Hey', null), ('Hey you', 'draft-1')]);
  });

  testWidgets('a text put back while the other one saves is saved', (
    tester,
  ) async {
    final autosave = autosaveOf()..changed(_draft('Hey'));
    await autosave.saveNow();
    final slow = Completer<Post>();
    answerWith((_) => slow.future);
    autosave.changed(_draft('Oops'));
    await tester.pump(DraftAutosave.pause);
    autosave.changed(_draft('Hey'));

    answerWith((id) async => _post(id!));
    slow.complete(_post('draft-1'));
    await tester.pump();
    await tester.pump(DraftAutosave.pause);

    expect(saves.last, ('Hey', 'draft-1'));
  });

  for (final failure in const [NetworkFailure(), UnknownFailure()]) {
    testWidgets('after $failure it tries again by itself', (tester) async {
      final autosave = autosaveOf();
      answerWith((_) async => throw failure);
      autosave.changed(_draft('Hey'));
      expect(await autosave.saveNow(), isFalse);

      answerWith((id) async => _post(id ?? 'draft-1'));
      await tester.pump(DraftAutosave.retryAfter);

      expect(saves, hasLength(2));
      expect(ids, ['draft-1']);
    });
  }

  testWidgets('a draft the server refuses waits for a change', (tester) async {
    final autosave = autosaveOf();
    answerWith((_) async => throw const ValidationFailure());
    autosave.changed(_draft('Hey'));
    await autosave.saveNow();
    await tester.pump(DraftAutosave.retryAfter);

    expect(saves, hasLength(1));
  });

  testWidgets('a draft discarded elsewhere is saved as a new one', (
    tester,
  ) async {
    final autosave = autosaveOf(draftId: 'gone', saved: _draft('Hey'));
    answerWith(
      (id) async => id == null ? _post('new') : throw const NotFoundFailure(),
    );
    autosave.changed(_draft('Hey you'));

    expect(await autosave.saveNow(), isTrue);
    expect(saves, [('Hey you', 'gone'), ('Hey you', null)]);
    expect(ids, ['new']);
  });

  testWidgets('on hold, nothing is saved until resumed', (tester) async {
    final autosave = autosaveOf()..changed(_draft('Hey'));
    await autosave.hold();
    await tester.pump(DraftAutosave.retryAfter);
    expect(saves, isEmpty);

    autosave.resume();
    await tester.pump(DraftAutosave.pause);
    expect(saves, [('Hey', null)]);
  });

  testWidgets('hold waits for the save under way', (tester) async {
    final autosave = autosaveOf();
    final slow = Completer<Post>();
    answerWith((_) => slow.future);
    autosave.changed(_draft('Hey'));
    await tester.pump(DraftAutosave.pause);
    var isHeld = false;
    unawaited(autosave.hold().then((_) => isHeld = true));
    await tester.pump();
    expect(isHeld, isFalse);

    slow.complete(_post('draft-1'));
    await tester.pump();
    expect(isHeld, isTrue);
    expect(ids, ['draft-1']);
  });

  testWidgets('finish saves the last change and does not try again', (
    tester,
  ) async {
    final autosave = autosaveOf();
    answerWith((_) async => throw const NetworkFailure());
    autosave.changed(_draft('Hey'));
    await autosave.finish();
    await tester.pump(DraftAutosave.retryAfter);

    expect(saves, hasLength(1));
  });

  testWidgets('forget saves nothing more, even a draft just discarded', (
    tester,
  ) async {
    var autosave = autosaveOf();
    final slow = Completer<Post>();
    answerWith((_) => slow.future);
    autosave.changed(_draft('Hey'));
    await autosave.hold();
    autosave
      ..forget()
      ..resume();
    await tester.pump(DraftAutosave.pause);
    await autosave.finish();
    expect(saves, isEmpty);

    autosave = autosaveOf(draftId: 'draft-1')..changed(_draft('Hey'));
    await tester.pump(DraftAutosave.pause);
    autosave.forget();
    slow.completeError(const NotFoundFailure());
    await tester.pump(DraftAutosave.retryAfter);
    expect(saves, [('Hey', 'draft-1')], reason: 'not brought back');
  });
}
