import 'dart:async';

import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/domain/domain.dart';

/// A value read from the API and shared by every watcher of a remote
/// repository's `watch…` stream.
///
/// It fetches on the first listen, on [refresh] (call it after each change),
/// and on every [RefreshBus] signal while watched. Before any value exists, a
/// failed fetch reaches the watchers as an error; afterwards the last value
/// stays and the failure is dropped, so a screen keeps its data offline.
///
/// When another user signs in, the value is forgotten and fetched again.
final class RemoteCache<T> {
  new({
    required this._fetch,
    required RefreshBus refreshBus,
    required Stream<User?> users,
  }) {
    refreshBus.signals.listen((_) => _refreshIfWatched());
    users.listen(_userChanged);
  }

  final Future<T> Function() _fetch;
  final StreamController<T> _changes = StreamController.broadcast();
  Future<T>? _inFlight;
  String? _userId;
  bool _knowsUser = false;

  // Each fetch is numbered as it starts. Watchers only move forward: an
  // answer older than the one shown, or than the last user switch, is
  // dropped, so a fetch that predates a change never overwrites it.
  int _started = 0;
  int _newest = 0;
  T? _value;
  bool _hasValue = false;

  /// The last value, if any, then every new one.
  Stream<T> watch() {
    late final StreamController<T> controller;
    StreamSubscription<T>? changes;
    controller = StreamController<T>(
      onListen: () {
        changes = _changes.stream.listen(
          controller.add,
          onError: controller.addError,
        );
        if (_hasValue) controller.add(_value as T);
        // Watchers that start together share one fetch.
        unawaited(_quietly(_inFlight ?? refresh()));
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  /// Fetches now, even while an older fetch is still running (it may predate
  /// a change), and gives every watcher the result. Throws what the fetch
  /// throws.
  Future<T> refresh() {
    final fetch = _load(++_started);
    _inFlight = fetch;
    return fetch;
  }

  /// [refresh] for after a change that already succeeded: a failed fetch
  /// must not turn it into an error.
  Future<void> refreshQuietly() => _quietly(refresh());

  void _refreshIfWatched() {
    if (_changes.hasListener) unawaited(refreshQuietly());
  }

  void _userChanged(User? user) {
    final first = !_knowsUser;
    if (!first && user?.id == _userId) return;
    _knowsUser = true;
    _userId = user?.id;
    // The first one is the stored session's user: what was fetched is theirs.
    if (first) return;
    _newest = _started;
    _inFlight = null;
    _value = null;
    _hasValue = false;
    if (user != null) _refreshIfWatched();
  }

  Future<void> _quietly(Future<T> fetch) async {
    try {
      await fetch;
    } on Object {
      // Watchers already got it, or keep their last value.
    }
  }

  Future<T> _load(int number) async {
    try {
      final value = await _fetch();
      if (number > _newest) {
        _newest = number;
        _value = value;
        _hasValue = true;
        _changes.add(value);
      }
      return value;
    } on Object catch (error, stackTrace) {
      if (!_hasValue && number == _started) {
        _changes.addError(error, stackTrace);
      }
      rethrow;
    } finally {
      if (number == _started) _inFlight = null;
    }
  }
}
