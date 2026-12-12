import 'package:pushit/data/local/value_cache.dart';

/// [ValueCaches] in memory: `saved[name][userId]` is what each read kept.
final class MemoryValueCaches {
  final Map<String, Map<String, Object?>> saved = {};

  ValueCache named(String name) => _Named(saved.putIfAbsent(name, () => {}));
}

final class _Named implements ValueCache {
  new(this._saved);

  final Map<String, Object?> _saved;

  @override
  Future<Object?> read(String userId) async => _saved[userId];

  @override
  Future<void> write(String userId, Object? json) async =>
      _saved[userId] = json;

  @override
  Future<void> clear() async => _saved.clear();
}

/// A cache whose every call fails, as a broken database would.
final class BrokenValueCache implements ValueCache {
  const new();

  @override
  Future<Object?> read(String userId) => Future.error(StateError('no'));

  @override
  Future<void> write(String userId, Object? json) =>
      Future.error(StateError('no'));

  @override
  Future<void> clear() => Future.error(StateError('no'));
}
