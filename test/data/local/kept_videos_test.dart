import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/data/local/kept_videos.dart';

void main() {
  late Directory folder; // fresh for each test
  late File picked;
  final now = DateTime(2026, 12, 12, 15);

  setUp(() {
    folder = Directory.systemTemp.createTempSync('kept_videos');
    picked = File('${folder.path}/picked.mp4')..writeAsBytesSync([1, 2, 3]);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  KeptVideos open({DateTime? at}) => KeptVideos(
    folder: () async => Directory('${folder.path}/kept'),
    clock: FixedClock(at ?? now),
  );

  test('keeps a copy of the picked file under the video id', () async {
    final kept = open();

    await kept.keep('v1', picked.path);
    picked.deleteSync(); // the picker's cache may go

    expect(await kept.has('v1'), isTrue);
    expect(await kept.has('v2'), isFalse);
    expect(File((await kept.pathOf('v1'))!).readAsBytesSync(), [1, 2, 3]);
  });

  test('a file that is gone keeps nothing, without failing', () async {
    final kept = open();

    await kept.keep('v1', '${folder.path}/missing.mp4');

    expect(await kept.has('v1'), isFalse);
  });

  test('keepOnly drops what is not needed, after a day', () async {
    await open().keep('v1', picked.path);
    await open().keep('v2', picked.path);

    // Within the day: a video still being composed is no post yet.
    await open(at: now.add(const Duration(hours: 23))).keepOnly({});
    expect(await open().has('v1'), isTrue);

    await open(at: now.add(const Duration(hours: 25))).keepOnly({'v2'});
    expect(await open().has('v1'), isFalse);
    expect(await open().has('v2'), isTrue);
  });

  test('a file name without a dot does not stop the clean-up', () async {
    await open().keep('v1', picked.path);
    final odd = File('${folder.path}/kept/notes')
      ..writeAsStringSync('?')
      ..setLastModifiedSync(now);

    await open(at: now.add(const Duration(hours: 25))).keepOnly({});

    expect(odd.existsSync(), isFalse);
    expect(await open().has('v1'), isFalse);
  });

  test('a copy cut short goes after a day, even for a kept video', () async {
    await open().keep('v1', picked.path);
    // The app died mid-copy, on a later pick of the same video.
    final part = File('${(await open().pathOf('v1'))!}.part')
      ..writeAsBytesSync([1])
      ..setLastModifiedSync(now);

    await open(at: now.add(const Duration(hours: 25))).keepOnly({'v1'});

    expect(part.existsSync(), isFalse);
    expect(await open().has('v1'), isTrue);
  });

  test('clear forgets every copy', () async {
    final kept = open();
    await kept.keep('v1', picked.path);

    await kept.clear();

    expect(await kept.has('v1'), isFalse);
  });
}
