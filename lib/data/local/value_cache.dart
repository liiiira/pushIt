import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// The last answer of one API read (the accounts, the plan, …), kept on the
/// phone for the signed-in user as the API's JSON: shown at the next start
/// before the network answers, and instead of an error while there is none
/// (I1).
abstract interface class ValueCache {
  /// What was kept for [userId], or `null` when nothing was.
  Future<Object?> read(String userId);

  Future<void> write(String userId, Object? json);

  /// Forgets every user's value: when nobody is signed in, nothing of anyone
  /// stays on the phone.
  Future<void> clear();
}

/// Where each read keeps its value, by a name such as `accounts`.
typedef ValueCaches = ValueCache Function(String name);

/// Keeps nothing: the default, for the fakes and the tests.
ValueCache keepNothing(String name) => const NoValueCache();

final class NoValueCache implements ValueCache {
  const new();

  @override
  Future<Object?> read(String userId) async => null;

  @override
  Future<void> write(String userId, Object? json) async {}

  @override
  Future<void> clear() async {}
}

/// The values in an SQLite database (sqflite): one row per name and user.
/// [named] is the [ValueCaches] the remote repositories take.
final class SqliteValueCaches {
  /// The factory and path are for tests; by default the app's database.
  new({this._factory, this._path});

  static const String _table = 'kept_value';
  static const String _create =
      'CREATE TABLE $_table ( '
      'name TEXT NOT NULL, '
      'user_id TEXT NOT NULL, '
      'json TEXT NOT NULL, '
      'saved_at TEXT NOT NULL, '
      'PRIMARY KEY (name, user_id))';

  final DatabaseFactory? _factory;
  final String? _path;
  Future<Database>? _database;

  ValueCache named(String name) => _SqliteValue(this, name);

  /// A failed open is not kept: the next use tries again (a full disk
  /// may have room by then).
  Future<Database> _open() =>
      _database ??= _openFresh().catchError((Object error, StackTrace stack) {
        _database = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<Database> _openFresh() async {
    // Read only now: without the sqflite plugin (tests) it throws, and the
    // caller treats the cache as best effort.
    final factory = _factory ?? databaseFactory;
    final path =
        _path ?? '${await factory.getDatabasesPath()}/pushit_values.db';
    return await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(_create),
      ),
    );
  }

  Future<void> close() async {
    final database = _database;
    _database = null;
    if (database != null) await (await database).close();
  }
}

final class _SqliteValue implements ValueCache {
  new(this._caches, this._name);

  final SqliteValueCaches _caches;
  final String _name;

  @override
  Future<Object?> read(String userId) async {
    final rows = await (await _caches._open()).query(
      SqliteValueCaches._table,
      columns: ['json'],
      where: 'name = ? AND user_id = ?',
      whereArgs: [_name, userId],
    );
    if (rows.isEmpty) return null;
    return jsonDecode(rows.single['json']! as String);
  }

  @override
  Future<void> write(String userId, Object? json) async {
    await (await _caches._open()).insert(SqliteValueCaches._table, {
      'name': _name,
      'user_id': userId,
      'json': jsonEncode(json),
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> clear() async {
    await (await _caches._open()).delete(
      SqliteValueCaches._table,
      where: 'name = ?',
      whereArgs: [_name],
    );
  }
}
