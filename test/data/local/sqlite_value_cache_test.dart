import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/local/value_cache.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _accounts = [
  {'id': 'a1', 'platform': 'youtube'},
  {'id': 'a2', 'platform': 'tiktok'},
];
const _usage = {'posts_this_month': 3, 'connected_accounts': 2};

void main() {
  late Directory folder; // fresh for each test

  setUpAll(sqfliteFfiInit);
  setUp(() => folder = Directory.systemTemp.createTempSync('value_cache'));
  tearDown(() => folder.deleteSync(recursive: true));

  SqliteValueCaches open() => SqliteValueCaches(
    factory: databaseFactoryFfi,
    path: '${folder.path}/values.db',
  );

  test("keeps each user's value by name, apart from the others", () async {
    final caches = open();
    final accounts = caches.named('accounts');
    final usage = caches.named('usage');

    await accounts.write('u1', _accounts);
    await usage.write('u1', _usage);

    expect(await accounts.read('u1'), _accounts);
    expect(await usage.read('u1'), _usage);
    expect(await accounts.read('u2'), isNull);
  });

  test('a failed open is tried again at the next use', () async {
    // Something in the way of the file, as on a full or unready disk.
    final blocker = Directory('${folder.path}/values.db')..createSync();
    final accounts = open().named('accounts');
    await expectLater(accounts.read('u1'), throwsA(anything));

    blocker.deleteSync();
    await accounts.write('u1', _accounts);

    expect(await accounts.read('u1'), _accounts);
  });

  test('what was written survives closing and opening again', () async {
    final first = open();
    await first.named('accounts').write('u1', _accounts);
    await first.close();

    expect(await open().named('accounts').read('u1'), _accounts);
  });

  test('a later write replaces the last one', () async {
    final accounts = open().named('accounts');
    await accounts.write('u1', _accounts);

    await accounts.write('u1', [_accounts.last]);

    expect(await accounts.read('u1'), [_accounts.last]);
  });

  test("clear forgets every user's value of its name only", () async {
    final caches = open();
    final accounts = caches.named('accounts');
    final usage = caches.named('usage');
    await accounts.write('u1', _accounts);
    await accounts.write('u2', _accounts);
    await usage.write('u1', _usage);

    await accounts.clear();

    expect(await accounts.read('u1'), isNull);
    expect(await accounts.read('u2'), isNull);
    expect(await usage.read('u1'), _usage);
  });
}
