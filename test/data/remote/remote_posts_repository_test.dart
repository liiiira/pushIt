import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/local/post_cache.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/post_json.dart';
import 'package:pushit/data/remote/remote_posts_repository.dart';
import 'package:pushit/domain/domain.dart';

import 'http/fake_server.dart';

Object? _example(String name) =>
    jsonDecode(File('docs/api/examples/$name.json').readAsStringSync());

JsonMap _object(String name) => _example(name)! as JsonMap;

final JsonMap _list = _object('posts_list');
final List<String> _ids = (_list['ids']! as List<Object?>).cast();
final String _draftId = _ids[0];
final String _brollId = _ids[1];
final String _tourId = _ids[2];

const _validation = {
  'error': {'code': 'validation', 'message': 'no'},
};

final DateTime _now = DateTime.utc(2026, 11, 12, 14, 48).toLocal();

User _user(String id) =>
    User(id: id, name: 'Lyes', email: '$id@example.com', isEmailVerified: true);

PostDraft _draft({String caption = 'The second half of the studio.'}) =>
    PostDraft(
      video: postFromJson(_object('posts_schedule')).video,
      title: 'Tour',
      caption: caption,
      platforms: const {PlatformId.tiktok, PlatformId.youtube},
      copies: const [PlatformCopy(platform: PlatformId.youtube, text: 'Hi')],
      coverAt: const Duration(seconds: 17),
      tiktok: const TikTokSettings(privacy: TikTokPrivacy.onlyMe),
      schedule: SameTime(DateTime.utc(2026, 11, 12, 18).toLocal()),
    );

void main() {
  late FakeServer server;
  late ApiClient api;
  late RefreshBus bus;
  late StreamController<User?> users;
  late RemotePostsRepository repository;

  /// Answers `GET posts` with [_list], and the rest with [other].
  FakeReply Function(RequestOptions) listOr(
    FakeReply Function(RequestOptions request) other,
  ) =>
      (request) => request.method == 'GET' && request.path == 'posts'
      ? (200, _list)
      : other(request);

  setUp(() {
    server = FakeServer((_) => (200, _list));
    api = ApiClient(
      baseUrl: 'http://api',
      session: MemorySessionStore(),
      adapter: server,
    );
    bus = RefreshBus();
    users = StreamController.broadcast(sync: true);
    repository = RemotePostsRepository(
      api: api,
      refreshBus: bus,
      clock: FixedClock(_now),
      users: users.stream,
    );
  });

  tearDown(() async {
    await repository.dispose();
    api.close();
    await bus.dispose();
    await users.close();
  });

  group('the local cache', () {
    late _MemoryPostCache cache; // fresh for each test

    setUp(() {
      cache = _MemoryPostCache();
      repository = RemotePostsRepository(
        api: api,
        refreshBus: bus,
        clock: FixedClock(_now),
        users: users.stream,
        cache: cache,
      );
    });

    test('keeps what it loaded, for the next start', () async {
      users.add(_user('u1'));

      await repository.watchPosts().first;
      await pumpEventQueue();

      expect([for (final post in cache.saved['u1']!) post['id']], _ids);
    });

    test('with no network after a restart, shows the cached posts', () async {
      cache.saved['u1'] = (_list['posts']! as List<Object?>).cast<JsonMap>();
      server.handle = (request) => throw noConnection(request);
      final events = <Object>[];
      users.add(_user('u1'));

      final subscription = repository.watchPosts().listen(
        (posts) => events.add(posts.map((p) => p.id).toList()),
        onError: events.add,
      );
      await pumpEventQueue();

      expect(events, [_ids]);
      await subscription.cancel();
    });

    test('a watcher from before the user is known gets them too', () async {
      // The assisted reminders watch the posts from the app's start; the
      // stored user is read while that first request is out (W2).
      cache.saved['u1'] = (_list['posts']! as List<Object?>).cast<JsonMap>();
      var first = true;
      server.handle = (request) {
        if (first) users.add(_user('u1'));
        first = false;
        throw noConnection(request);
      };
      final events = <Object>[];
      final subscription = repository.watchPosts().listen(
        (posts) => events.add(posts.map((p) => p.id).toList()),
        onError: events.add,
      );
      await pumpEventQueue();

      expect(events, [_ids]);
      await subscription.cancel();
    });

    test('a cache that fails never stops the posts', () async {
      repository = RemotePostsRepository(
        api: api,
        refreshBus: bus,
        clock: FixedClock(_now),
        users: users.stream,
        cache: _BrokenPostCache(),
      );
      users.add(_user('u1'));

      expect((await repository.watchPosts().first).map((p) => p.id), _ids);
      users.add(null);
      await pumpEventQueue();
    });

    test('signing out forgets what it kept', () async {
      users.add(_user('u1'));
      await repository.watchPosts().first;
      await pumpEventQueue();

      users.add(null);
      await pumpEventQueue();

      expect(cache.saved, isEmpty);
    });

    test(
      'starting signed out forgets what a cut-short sign-out left',
      () async {
        cache.saved['u1'] = (_list['posts']! as List<Object?>).cast<JsonMap>();

        users.add(null);
        await pumpEventQueue();

        expect(cache.saved, isEmpty);
      },
    );
  });

  group('watchPosts', () {
    test('loads every post, in the order of the ids', () async {
      final posts = await repository.watchPosts().first;
      expect(posts.map((p) => p.id), _ids);
      expect(posts.first.isDraft, isTrue);
    });

    test('then asks only for changes, and drops posts that are gone', () async {
      final seen = <List<String>>[];
      final subscription = repository.watchPosts().listen(
        (posts) => seen.add([for (final p in posts) '${p.id}:${p.caption}']),
      );
      await pumpEventQueue();
      final changed = {..._object('posts_get'), 'caption': 'Changed'};
      server.handle = (_) => (
        200,
        {
          'ids': [_brollId, _tourId],
          'posts': [changed],
          'as_of': '2026-11-12T14:50:00Z',
        },
      );
      bus.signal(RefreshReason.resumed);
      await pumpEventQueue();

      expect(
        server.to('posts').last.queryParameters['updated_since'],
        _list['as_of'],
      );
      expect(seen.last.map((line) => line.split(':').first), [
        _brollId,
        _tourId,
      ]);
      expect(seen.last.first, endsWith(':Changed'));
      await subscription.cancel();
    });

    test('asks for everything again when a post is unknown', () async {
      server.handle = (request) =>
          request.queryParameters.containsKey('updated_since')
          ? (
              200,
              {
                'ids': _ids,
                'posts': <Object?>[],
                'as_of': '2026-11-12T14:50:00Z',
              },
            )
          : (
              200,
              server.requests.length == 1
                  ? {
                      ..._list,
                      'ids': [_tourId],
                      'posts': [_object('posts_schedule')],
                    }
                  : _list,
            );
      final subscription = repository.watchPosts().listen((_) {});
      await pumpEventQueue();
      bus.signal(RefreshReason.pushed);
      await pumpEventQueue();
      expect((await repository.watchPosts().first).map((p) => p.id), _ids);
      await subscription.cancel();
    });

    test('a first load that fails is an error, a later one is not', () async {
      server.handle = (request) => throw noConnection(request);
      final events = <Object>[];
      final subscription = repository.watchPosts().listen(
        (posts) => events.add(posts.length),
        onError: events.add,
      );
      await pumpEventQueue();
      expect(events, [const NetworkFailure()]);

      server.handle = (_) => (200, _list);
      bus.signal(RefreshReason.resumed);
      await pumpEventQueue();
      server.handle = (request) => throw noConnection(request);
      bus.signal(RefreshReason.resumed);
      await pumpEventQueue();
      expect(events, [const NetworkFailure(), 3]);
      await subscription.cancel();
    });

    test("another user never sees the last one's posts", () async {
      users.add(_user('u1'));
      expect(await repository.watchPosts().first, hasLength(3));

      users.add(null);
      server.handle = (_) => (
        200,
        {
          'ids': <Object?>[],
          'posts': <Object?>[],
          'as_of': '2026-11-12T14:50:00Z',
        },
      );
      users.add(_user('u2'));

      expect(await repository.watchPosts().first, isEmpty);
      expect(
        server.to('posts').last.queryParameters,
        isNot(contains('updated_since')),
      );
    });

    testWidgets('polls while a post is being published, and stops after', (
      tester,
    ) async {
      final busy = jsonDecode(jsonEncode(_list)) as JsonMap;
      final target =
          (((busy['posts']! as List<Object?>)[2]! as JsonMap)['targets']!
                  as List<Object?>)[0]!
              as JsonMap;
      target['status'] = 'uploading';
      server.handle = (_) => (200, busy);
      final subscription = repository.watchPosts().listen((_) {});
      await tester.pump(const Duration(seconds: 1));
      expect(server.to('posts'), hasLength(1));
      await tester.pump(RemotePostsRepository.pollInterval);
      expect(server.to('posts'), hasLength(2));

      target['status'] = 'published';
      await tester.pump(RemotePostsRepository.pollInterval);
      final calls = server.to('posts').length;
      await tester.pump(const Duration(minutes: 1));
      expect(server.to('posts'), hasLength(calls));
      unawaited(subscription.cancel());
    });
  });

  group('the title', () {
    test("is the post's own, and names it", () {
      final post = postFromJson(_object('posts_schedule'));
      expect(post.givenTitle, 'Studio tour, part 2');
      expect(post.title, 'Studio tour, part 2');
    });

    test("a post kept before 0.3.6 has none: YouTube's copy names it", () {
      final kept = {..._object('posts_schedule')}..remove('title');
      final copies = [
        {'platform': 'youtube', 'title': 'Old tour', 'text': 'Hi'},
      ];
      final post = postFromJson({...kept, 'copies': copies});
      expect(post.givenTitle, '');
      expect(post.title, 'Old tour');
    });
  });

  test('watchPost follows one post, and reports a missing one', () async {
    expect((await repository.watchPost(_tourId).first).id, _tourId);
    await expectLater(
      repository.watchPost('nope'),
      emitsError(const NotFoundFailure()),
    );
  });

  group('schedule', () {
    test('sends the draft and keeps the new post', () async {
      await repository.watchPosts().first;
      server.handle = listOr((_) => (201, _object('posts_schedule')));

      final post = await repository.schedule(_draft(), draftId: _draftId);

      expect(post.id, _tourId);
      final request = server.requests.firstWhere((r) => r.method == 'POST');
      expect(request.path, 'posts');
      expect(request.headers['Idempotency-Key'], isNotEmpty);
      expect(FakeServer.bodyOf(request), {
        'draft_id': _draftId,
        'draft': {
          'video_id': _draft().video!.id,
          'title': 'Tour',
          'caption': 'The second half of the studio.',
          'platforms': ['youtube', 'tiktok'],
          'copies': [
            {'platform': 'youtube', 'title': null, 'text': 'Hi'},
          ],
          'cover_at_ms': 17000,
          'tiktok': {
            'privacy': 'onlyMe',
            'allow_comments': false,
            'allow_duet': false,
            'allow_stitch': false,
            'is_commercial': false,
          },
          'schedule': {'same_time': '2026-11-12T18:00:00.000Z'},
        },
      });
    });

    Future<List<Object?>> keysOf(
      List<PostDraft> drafts,
      FakeReply? reply,
    ) async {
      server.handle = (request) => reply ?? (throw noConnection(request));
      for (final draft in drafts) {
        await expectLater(
          repository.schedule(draft),
          throwsA(isA<AppFailure>()),
        );
      }
      return [
        for (final request in server.to('posts'))
          request.headers['Idempotency-Key'],
      ];
    }

    test('a second try after a lost answer reuses the key', () async {
      final keys = await keysOf([_draft(), _draft()], null);
      expect(keys.first, keys.last);
    });

    test('so does one whose draft was saved in between', () async {
      server.handle = (request) => throw noConnection(request);
      for (final draftId in [null, _draftId]) {
        await expectLater(
          repository.schedule(_draft(), draftId: draftId),
          throwsA(isA<NetworkFailure>()),
        );
      }
      final keys = [
        for (final request in server.to('posts'))
          request.headers['Idempotency-Key'],
      ];
      expect(keys, hasLength(2));
      expect(keys.toSet(), hasLength(1));
    });

    test(
      'a changed draft, or one the server refused, gets a new key',
      () async {
        final changed = await keysOf([_draft(), _draft(caption: 'New')], null);
        expect(changed.toSet(), hasLength(2));
        server.requests.clear();
        final refused = await keysOf([_draft(), _draft()], (400, _validation));
        expect(refused.toSet(), hasLength(2));
      },
    );
  });

  test('an answer older than a change does not undo it', () async {
    await repository.watchPosts().first;
    final slow = Completer<void>();
    final delayed = _DelayedServer(slow.future, _list);
    final slowApi = ApiClient(
      baseUrl: 'http://api',
      session: MemorySessionStore(),
      adapter: delayed,
    );
    final slowRepository = RemotePostsRepository(
      api: slowApi,
      refreshBus: bus,
      clock: FixedClock(_now),
      users: users.stream,
    );
    final seen = <int>[];
    final subscription = slowRepository.watchPosts().listen(
      (posts) => seen.add(posts.length),
    );
    await pumpEventQueue();
    await slowRepository.cancel(_tourId);
    slow.complete();
    await pumpEventQueue();
    expect(seen, isNotEmpty);
    expect(seen, everyElement(2));
    await subscription.cancel();
    await slowRepository.dispose();
    slowApi.close();
  });

  group('the other actions', () {
    Future<RequestOptions> sent(
      Future<void> Function() action,
      FakeReply reply,
    ) async {
      server.handle = listOr((_) => reply);
      await action();
      return server.requests.firstWhere((r) => r.path != 'posts');
    }

    test('saveDraft creates, or updates a draft', () async {
      final reply = (201, _object('drafts_save'));
      final created = await sent(() => repository.saveDraft(_draft()), reply);
      expect((created.method, created.path), ('POST', 'drafts'));
      server.requests.clear();
      final updated = await sent(
        () => repository.saveDraft(_draft(), draftId: _draftId),
        reply,
      );
      expect((updated.method, updated.path), ('PUT', 'drafts/$_draftId'));
    });

    test('a first save whose answer was lost keeps its key', () async {
      Future<Object?> keyOf(PostDraft draft, FakeReply? reply) async {
        server.requests.clear();
        server.handle = listOr(
          (request) => reply ?? (throw noConnection(request)),
        );
        await repository.saveDraft(draft).then<void>((_) {}, onError: (_) {});
        return server.to('drafts').single.headers['Idempotency-Key'];
      }

      final lost = await keyOf(_draft(), null);
      expect(lost, isNotEmpty);
      final saved = (201, _object('drafts_save'));
      expect(
        await keyOf(_draft(caption: 'Later'), saved),
        lost,
        reason: 'the same post, written further',
      );
      expect(await keyOf(_draft(), saved), isNot(lost), reason: 'a new draft');
    });

    test('discardDraft and cancel', () async {
      final discarded = await sent(() => repository.discardDraft(_draftId), (
        204,
        null,
      ));
      expect(
        (discarded.method, discarded.path),
        ('DELETE', 'drafts/$_draftId'),
      );
      server.requests.clear();
      final cancelled = await sent(() => repository.cancel(_tourId), (
        204,
        null,
      ));
      expect(
        (cancelled.method, cancelled.path),
        ('POST', 'posts/$_tourId/cancel'),
      );
    });

    test('reschedule per platform', () async {
      final request = await sent(
        () => repository.reschedule(
          _tourId,
          PerPlatform({PlatformId.x: DateTime.utc(2026, 11, 13, 8)}),
        ),
        (200, _object('posts_reschedule')),
      );
      expect(
        (request.method, request.path),
        ('PUT', 'posts/$_tourId/schedule'),
      );
      expect(request.data, {
        'per_platform': {'x': '2026-11-13T08:00:00.000Z'},
      });
    });

    test('editEverywhere sends only what changed', () async {
      late List<EditResult> results;
      final request = await sent(() async {
        results = await repository.editEverywhere(_brollId, caption: 'New');
      }, (200, _example('posts_edit')));
      expect(request.data, {'caption': 'New'});
      expect(results, const [
        EditResult(platform: PlatformId.youtube, outcome: EditOutcome.applied),
        EditResult(
          platform: PlatformId.tiktok,
          outcome: EditOutcome.notSupported,
        ),
      ]);
    });

    test('retry, confirm and snooze name the platform', () async {
      final target = 'posts/$_brollId/targets/tiktok';
      final retried = await sent(
        () => repository.retry(_brollId, PlatformId.tiktok),
        (200, _object('posts_retry')),
      );
      expect(retried.path, '$target/retry');
      server.requests.clear();
      final confirmed = await sent(
        () => repository.confirmAssisted(_brollId, PlatformId.tiktok),
        (204, null),
      );
      expect(confirmed.path, '$target/confirm');
      server.requests.clear();
      final snoozed = await sent(
        () => repository.snoozeAssisted(
          _brollId,
          PlatformId.tiktok,
          const Duration(minutes: 30),
        ),
        (204, null),
      );
      expect(snoozed.path, '$target/snooze');
      expect(snoozed.data, {'delay_ms': 1800000});
    });

    test('a refusal reaches the caller', () async {
      server.handle = listOr((_) => (400, _validation));
      await expectLater(
        repository.cancel(_tourId),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('deleteEverywhere', () {
    List<JsonMap> steps(String outcome) => [
      {'platform': 'youtube', 'method': 'automatic', 'outcome': outcome},
    ];

    testWidgets(
      'polls until nothing is left to do, through a lost connection',
      (tester) async {
        var polls = 0;
        server.handle = listOr((request) {
          if (request.method == 'POST') return (202, steps('pending'));
          polls++;
          if (polls == 1) throw noConnection(request);
          return (200, steps(polls < 3 ? 'pending' : 'removed'));
        });
        final outcomes = <DeletionOutcome>[];
        var isDone = false;
        repository
            .deleteEverywhere(_brollId)
            .listen(
              (steps) => outcomes.add(steps.single.outcome),
              onDone: () => isDone = true,
            );
        await tester.pump(RemotePostsRepository.pollInterval * 4);
        expect(outcomes.first, DeletionOutcome.pending);
        expect(outcomes.last, DeletionOutcome.removed);
        expect(isDone, isTrue);
        expect(polls, 3);
      },
    );

    testWidgets('leaving stops the polling', (tester) async {
      server.handle = listOr((_) => (200, steps('awaitingUser')));
      final subscription = repository.deleteEverywhere(_brollId).listen((_) {});
      await tester.pump(const Duration(seconds: 1));
      unawaited(subscription.cancel());
      final calls = server.requests.length;
      await tester.pump(const Duration(minutes: 1));
      expect(server.requests, hasLength(calls));
    });

    test('a deletion that cannot start is an error', () async {
      server.handle = (request) => throw noConnection(request);
      await expectLater(
        repository.deleteEverywhere(_brollId),
        emitsInOrder([emitsError(const NetworkFailure()), emitsDone]),
      );
    });
  });
}

/// Answers `GET posts` only once [gate] completes, like a slow connection.
final class _DelayedServer implements HttpClientAdapter {
  new(this.gate, this.list);

  final Future<void> gate;
  final JsonMap list;
  bool _isCancelled = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? body;
    if (options.method == 'GET') {
      // What the server knew when the request reached it.
      final ids = [...list['ids']! as List<Object?>];
      if (_isCancelled) ids.remove(_tourId);
      await gate;
      body = {...list, 'ids': ids};
    } else {
      _isCancelled = true;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      body == null ? 204 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final class _MemoryPostCache implements PostCache {
  final Map<String, List<JsonMap>> saved = {};

  @override
  Future<List<JsonMap>?> read(String userId) async => saved[userId];

  @override
  Future<void> write(String userId, List<JsonMap> posts) async =>
      saved[userId] = posts;

  @override
  Future<void> clear() async => saved.clear();
}

final class _BrokenPostCache implements PostCache {
  @override
  Future<List<JsonMap>?> read(String userId) => Future.error(StateError('no'));

  @override
  Future<void> write(String userId, List<JsonMap> posts) =>
      Future.error(StateError('no'));

  @override
  Future<void> clear() => Future.error(StateError('no'));
}
