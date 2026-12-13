import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// The posts the app last fetched, kept on the phone per user, as the API's
/// JSON: shown at the next start before the network answers, and instead
/// of an error while there is none (I1).
abstract interface class PostCache {
  /// The user's posts in order, or `null` when none were kept.
  Future<List<Map<String, Object?>>?> read(String userId);

  Future<void> write(String userId, List<Map<String, Object?>> posts);

  /// Forgets every user's posts: when nobody is signed in, nothing of anyone
  /// stays on the phone.
  Future<void> clear();
}

/// Keeps nothing: the fakes and the tests that need no cache.
final class NoPostCache implements PostCache {
  const new();

  @override
  Future<List<Map<String, Object?>>?> read(String userId) async => null;

  @override
  Future<void> write(String userId, List<Map<String, Object?>> posts) async {}

  @override
  Future<void> clear() async {}
}

/// [PostCache] in an SQLite database (sqflite): one row per user.
final class SqlitePostCache implements PostCache {
  /// The factory and path are for tests; by default the app's database.
  new({this._factory, this._path});

  static const String _table = 'post_cache';
  static const String _create =
      'CREATE TABLE $_table ( '
      'user_id TEXT PRIMARY KEY, '
      'posts TEXT NOT NULL, '
      'saved_at TEXT NOT NULL)';

  final DatabaseFactory? _factory;
  final String? _path;
  Future<Database>? _database;

  /// A failed open is not kept: the next use tries again (a full disk
  /// may have room by then).
  Future<Database> _open() =>
      _database ??= _openFresh().catchError((Object error, StackTrace stack) {
        _database = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<Database> _openFresh() async {
    // Read only now: without the sqflite plugin (tests) it throws, and the
    // repository treats the cache as best effort.
    final factory = _factory ?? databaseFactory;
    final path = _path ?? '${await factory.getDatabasesPath()}/pushit_cache.db';
    return await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(_create),
      ),
    );
  }

  @override
  Future<List<Map<String, Object?>>?> read(String userId) async {
    final rows = await (await _open()).query(
      _table,
      columns: ['posts'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    if (rows.isEmpty) return null;
    final posts = jsonDecode(rows.single['posts']! as String) as List<Object?>;
    return posts.cast<Map<String, Object?>>();
  }

  @override
  Future<void> write(String userId, List<Map<String, Object?>> posts) async {
    await (await _open()).insert(_table, {
      'user_id': userId,
      'posts': jsonEncode(posts),
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> clear() async {
    await (await _open()).delete(_table);
  }

  Future<void> close() async {
    final database = _database;
    _database = null;
    if (database != null) await (await database).close();
  }
}
