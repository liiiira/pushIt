import 'dart:async';
import 'dart:math';

import 'package:pushit/core/clock.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/local/post_cache.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/post_json.dart';
import 'package:pushit/domain/domain.dart';

/// Posts and drafts over the API (docs/API.md §4.6), kept in memory.
///
/// The cache refreshes on the first listen, after each change and on
/// [RefreshBus] signals, and polls while a post is being published. It is
/// emptied when another user signs in. The phone keeps the last posts for a
/// start without network ([PostCache]) while someone is signed in.
final class RemotePostsRepository implements PostsRepository {
  new({
    required this._api,
    required this._clock,
    required RefreshBus refreshBus,
    required Stream<User?> users,
    this._cache = const NoPostCache(),
  }) {
    _subscriptions.addAll([
      refreshBus.signals.listen((_) => _refreshIfWatched()),
      users.listen(_userChanged),
    ]);
  }

  /// How often the app asks again while the server is working on a post.
  static const Duration pollInterval = Duration(seconds: 3);

  final ApiClient _api;
  final Clock _clock;

  /// The last posts on the phone: shown before the network answers, and
  /// instead of an error while there is none.
  final PostCache _cache;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  final StreamController<List<Post>> _changes = StreamController.broadcast();

  List<Post>? _posts;

  /// Each post's JSON, as the API sent it: what the cache keeps.
  Map<String, JsonMap> _raw = {};
  String? _asOf;
  String? _userId;

  // Counts the changes made here, so an answer older than one is ignored.
  int _revision = 0;
  Future<void>? _loading;
  Timer? _poll;

  // The key of each request to create something whose answer was lost: trying
  // again must not create a second one. A post to schedule is known by its
  // content, a new draft by its video, as its text goes on changing.
  final Map<Object?, String> _keys = {};

  Future<void> dispose() async {
    _poll?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_changes.close());
  }

  @override
  Stream<List<Post>> watchPosts() => Stream.multi((controller) {
    final posts = _posts;
    if (posts != null) controller.add(posts);
    final changes = _changes.stream.listen(
      controller.add,
      onError: controller.addError,
    );
    controller.onCancel = () {
      unawaited(changes.cancel());
      if (!_changes.hasListener) _poll?.cancel();
    };
    unawaited(_refresh());
  });

  @override
  Stream<Post> watchPost(String id) => watchPosts()
      .map(
        (posts) =>
            posts.where((p) => p.id == id).firstOrNull ??
            (throw const NotFoundFailure()),
      )
      .distinct();

  @override
  Future<Post> saveDraft(PostDraft draft, {String? draftId}) async {
    final body = draftToJson(draft);
    return _keep(
      draftId == null
          ? await _create('drafts', body: body, attempt: draft.video?.id)
          : await _api.put('drafts/$draftId', body: body),
    );
  }

  @override
  Future<void> discardDraft(String id) async {
    await _api.delete('drafts/$id');
    _drop(id);
  }

  @override
  Future<Post> schedule(PostDraft draft, {String? draftId}) async {
    final body = await _create(
      'posts',
      body: {'draft': draftToJson(draft), 'draft_id': ?draftId},
      attempt: draft,
    );
    if (draftId != null) _posts = _without(draftId);
    return _keep(body);
  }

  @override
  Future<Post> reschedule(String postId, ScheduleChoice choice) async => _keep(
    await _api.put('posts/$postId/schedule', body: scheduleToJson(choice)),
  );

  @override
  Future<void> cancel(String postId) async {
    await _api.post('posts/$postId/cancel');
    _drop(postId);
  }

  @override
  Future<Post> retry(String postId, PlatformId platform) async =>
      _keep(await _api.post('${_targetPath(postId, platform)}/retry'));

  @override
  Future<List<EditResult>> editEverywhere(
    String postId, {
    String? title,
    String? caption,
  }) async {
    final body = await _api.post(
      'posts/$postId/edit',
      body: {'title': ?title, 'caption': ?caption},
    );
    _changed();
    return List.unmodifiable(decodeList(body, editResultFromJson));
  }

  @override
  Future<void> confirmAssisted(String postId, PlatformId platform) async {
    await _api.post('${_targetPath(postId, platform)}/confirm');
    _changed();
  }

  @override
  Future<void> snoozeAssisted(
    String postId,
    PlatformId platform,
    Duration delay,
  ) async {
    await _api.post(
      '${_targetPath(postId, platform)}/snooze',
      body: {'delay_ms': delay.inMilliseconds},
    );
    _changed();
  }

  /// Starts the deletion, then polls it until no step is pending or waiting
  /// for the creator. A lost connection only delays the next poll.
  @override
  Stream<List<DeletionStep>> deleteEverywhere(String postId) {
    final path = 'posts/$postId/deletion';
    Timer? next;
    var isCancelled = false;
    late final StreamController<List<DeletionStep>> controller;

    Future<void> ask(Future<Object?> Function() request) async {
      void askAgain() => next = Timer(
        pollInterval,
        () => unawaited(ask(() => _api.get(path))),
      );

      try {
        final steps = decodeList(await request(), deletionStepFromJson);
        if (isCancelled) return;
        controller.add(List.unmodifiable(steps));
        if (steps.any(_isUnsettled)) return askAgain();
      } on NetworkFailure catch (error) {
        if (isCancelled) return;
        // `next` is set once the deletion has started.
        if (next != null) return askAgain();
        controller.addError(error);
      } on AppFailure catch (error) {
        if (isCancelled) return;
        controller.addError(error);
      }
      _changed();
      unawaited(controller.close());
    }

    controller = StreamController(
      onListen: () => unawaited(ask(() => _api.post(path))),
      onCancel: () {
        isCancelled = true;
        next?.cancel();
        _changed();
      },
    );
    return controller.stream;
  }

  static bool _isUnsettled(DeletionStep step) => switch (step.outcome) {
    DeletionOutcome.pending || DeletionOutcome.awaitingUser => true,
    DeletionOutcome.removed || DeletionOutcome.failed => false,
  };

  static String _targetPath(String postId, PlatformId platform) =>
      'posts/$postId/targets/${platform.name}';

  /// Posts [body] with the key of the same [attempt], if its answer was lost.
  Future<Object?> _create(
    String path, {
    required Object body,
    required Object? attempt,
  }) async {
    final key = _keys.putIfAbsent(attempt, _newKey);
    final Object? answer;
    try {
      answer = await _api.post(
        path,
        body: body,
        headers: {'Idempotency-Key': key},
      );
    } on NetworkFailure {
      rethrow;
    } on UnknownFailure {
      rethrow;
    } on AppFailure {
      // The server refused it: nothing was created.
      _keys.remove(attempt);
      rethrow;
    }
    _keys.remove(attempt);
    return answer;
  }

  static String _newKey() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  void _userChanged(User? user) {
    // Nobody signed in, after a sign-out or at a start without a session:
    // nothing of anyone stays on the phone, even what a sign-out cut short
    // left behind.
    if (user == null) _bestEffort(_cache.clear());
    if (user?.id == _userId) return;
    _userId = user?.id;
    _posts = null;
    _raw = {};
    _asOf = null;
    _keys.clear();
    _revision++;
    _poll?.cancel();
    if (user != null) _refreshIfWatched();
  }

  /// Puts the post of an answer in the cache, then asks for the rest.
  Post _keep(Object? body) {
    final post = decodeObject(body, postFromJson);
    final others = _without(post.id);
    if (others != null) {
      if (body is JsonMap) _raw[post.id] = body;
      _posts = List.unmodifiable(
        <Post>[...others, post]
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );
      _changes.add(_posts!);
      _save();
    }
    _changed();
    return post;
  }

  void _drop(String id) {
    final others = _without(id);
    if (others != null) {
      _raw.remove(id);
      _posts = others;
      _changes.add(others);
      _save();
    }
    _changed();
  }

  List<Post>? _without(String id) {
    final posts = _posts;
    return posts == null
        ? null
        : List.unmodifiable(posts.where((p) => p.id != id));
  }

  void _changed() {
    _revision++;
    _refreshIfWatched();
  }

  void _refreshIfWatched() {
    if (_changes.hasListener) unawaited(_refresh());
  }

  Future<void> _refresh() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  /// Never throws: a failure reaches the listeners only while there is
  /// nothing to show.
  Future<void> _load() async {
    while (true) {
      // Again on each round: a load that started before the user was known
      // goes round once they are, and shows their kept posts.
      if (_posts == null) await _restore();
      final revision = _revision;
      try {
        final since = _asOf;
        final body = await _api.get(
          'posts',
          query: since == null ? null : {'updated_since': since},
        );
        if (revision != _revision) continue;
        if (!_merge(decodeObject(body, _pageFromJson), isFull: since == null)) {
          _asOf = null;
          continue;
        }
      } on AppFailure catch (error) {
        if (revision != _revision) continue;
        if (_posts == null && !_changes.isClosed) _changes.addError(error);
      }
      _planPoll();
      return;
    }
  }

  /// Returns whether every id is known; if not, everything is asked again.
  bool _merge(_Page page, {required bool isFull}) {
    final known = {
      if (!isFull)
        for (final post in _posts ?? const <Post>[]) post.id: post,
      for (final post in page.posts) post.id: post,
    };
    if (!page.ids.every(known.containsKey)) {
      if (isFull) {
        throw const UnknownFailure(FormatException('A listed post is missing'));
      }
      return false;
    }
    _asOf = page.asOf;
    final posts = _posts = List.unmodifiable([
      for (final id in page.ids) known[id]!,
    ]);
    final raw = {..._raw, ...page.raw};
    _raw = {for (final id in page.ids) id: ?raw[id]};
    if (!_changes.isClosed) _changes.add(posts);
    _save();
    return true;
  }

  /// The cached posts of this user, until the network answers. A cache that
  /// cannot be read is skipped: the network decides.
  Future<void> _restore() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final saved = await _cache.read(userId);
      if (saved == null || _posts != null || userId != _userId) return;
      final posts = _posts = List.unmodifiable(saved.map(postFromJson));
      _raw = {for (final json in saved) json.string('id'): json};
      if (!_changes.isClosed) _changes.add(posts);
    } on Object {
      return;
    }
  }

  void _save() {
    final userId = _userId;
    final posts = _posts;
    if (userId == null || posts == null) return;
    final kept = [for (final post in posts) ?_raw[post.id]];
    if (kept.length == posts.length) _bestEffort(_cache.write(userId, kept));
  }

  /// The cache only helps: a failure to keep or forget changes nothing else.
  static void _bestEffort(Future<void> work) =>
      unawaited(work.catchError((Object _) {}));

  static _Page _pageFromJson(JsonMap json) => (
    ids: [
      for (final id in json['ids']! as List<Object?>)
        if (id is String) id else throw const FormatException('Bad id'),
    ],
    posts: json.objects('posts').map(postFromJson).toList(),
    raw: {for (final post in json.objects('posts')) post.string('id'): post},
    asOf: json.string('as_of'),
  );

  /// Asks again soon while the server works on a post, and otherwise when
  /// the next one is due.
  void _planPoll() {
    _poll?.cancel();
    if (!_changes.hasListener) return;
    final now = _clock.now();
    Duration? wait;
    for (final target in [
      for (final post in _posts ?? const <Post>[])
        if (!post.isDraft) ...post.targets,
    ]) {
      final untilDue = switch (target) {
        PostTarget(status: TargetStatus.uploading || TargetStatus.processing) =>
          Duration.zero,
        PostTarget(status: TargetStatus.scheduled, :final scheduledAt?) =>
          scheduledAt.difference(now),
        _ => null,
      };
      if (untilDue == null) continue;
      final next = untilDue < pollInterval ? pollInterval : untilDue;
      if (wait == null || next < wait) wait = next;
    }
    if (wait != null) _poll = Timer(wait, _refreshIfWatched);
  }
}

typedef _Page = ({
  List<String> ids,
  List<Post> posts,
  Map<String, JsonMap> raw,
  String asOf,
});
