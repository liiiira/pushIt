import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/local/post_cache.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _posts = [
  {'id': 'p1', 'caption': 'Morning b-roll'},
  {'id': 'p2', 'caption': 'Mic test'},
];

void main() {
  late Directory folder; // fresh for each test

  setUpAll(sqfliteFfiInit);
  setUp(() => folder = Directory.systemTemp.createTempSync('post_cache'));
  tearDown(() => folder.deleteSync(recursive: true));

  SqlitePostCache open() => SqlitePostCache(
    factory: databaseFactoryFfi,
    path: '${folder.path}/pushit.db',
  );

  test("keeps each user's posts in order, apart from other users'", () async {
    final cache = open();

    await cache.write('u1', _posts);

    expect(await cache.read('u1'), _posts);
    expect(await cache.read('u2'), isNull);
  });

  test('a failed open is tried again at the next use', () async {
    // Something in the way of the file, as on a full or unready disk.
    final blocker = Directory('${folder.path}/pushit.db')..createSync();
    final cache = open();
    await expectLater(cache.read('u1'), throwsA(anything));

    blocker.deleteSync();
    await cache.write('u1', _posts);

    expect(await cache.read('u1'), _posts);
  });

  test('what was written survives closing and opening again', () async {
    final first = open();
    await first.write('u1', _posts);
    await first.close();

    expect(await open().read('u1'), _posts);
  });

  test(
    "a later write replaces the last one; clear forgets every user's",
    () async {
      final cache = open();
      await cache.write('u1', _posts);
      await cache.write('u2', _posts);

      await cache.write('u1', [_posts.last]);
      expect(await cache.read('u1'), [_posts.last]);

      await cache.clear();
      expect(await cache.read('u1'), isNull);
      expect(await cache.read('u2'), isNull);
    },
  );
}
