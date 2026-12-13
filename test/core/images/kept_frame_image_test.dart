import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/images/kept_frame_image.dart';

void main() {
  late Directory folder; // fresh for each test
  late int fetches;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('kept_frames');
    fetches = 0;
  });
  tearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  Future<Directory> kept() async => Directory('${folder.path}/kept_frames');

  KeptFrameImage online(String url) => KeptFrameImage(
    url,
    folder: kept,
    fetch: (_) async {
      fetches++;
      return Uint8List.fromList([1, 2, 3]);
    },
  );

  KeptFrameImage offline(String url) => KeptFrameImage(
    url,
    folder: kept,
    fetch: (_) async => throw const SocketException('offline'),
  );

  const signed = 'https://s.example/b/frames/u1/0.jpg?X-Amz-Signature=a';
  const signedAgain = 'https://s.example/b/frames/u1/0.jpg?X-Amz-Signature=b';

  test('a frame loaded once shows again offline', () async {
    expect(await online(signed).bytes(), [1, 2, 3]);

    expect(await offline(signedAgain).bytes(), [1, 2, 3]);
    expect(fetches, 1);
  });

  test('a kept frame is not downloaded again', () async {
    await online(signed).bytes();
    await online(signedAgain).bytes();

    expect(fetches, 1);
  });

  test('offline, a frame never loaded fails, so the thumbnail shows its '
      'block', () async {
    await expectLater(offline(signed).bytes(), throwsA(isA<SocketException>()));
  });

  test('the same file signed again is the same picture', () {
    expect(online(signed), online(signedAgain));
    expect(online(signed).hashCode, online(signedAgain).hashCode);
    expect(
      online(signed),
      isNot(online('https://s.example/b/frames/u1/1000.jpg?X-Amz-Signature=a')),
    );
  });

  test('clearKeptFrames forgets them all', () async {
    await online(signed).bytes();

    await clearKeptFrames(folder: kept);

    expect((await kept()).existsSync(), isFalse);
  });

  test('a frame still downloading at sign-out is not kept', () async {
    final arriving = Completer<Uint8List>();
    final image = KeptFrameImage(
      signed,
      folder: kept,
      fetch: (_) => arriving.future,
    );

    final shown = image.bytes();
    await clearKeptFrames(folder: kept);
    arriving.complete(Uint8List.fromList([1, 2, 3]));

    expect(await shown, [1, 2, 3]); // shown, but not kept
    expect(fetches, 0);
    expect(
      File('${(await kept()).path}/${keptFrameName(signed)}').existsSync(),
      isFalse,
    );
  });

  group('keepOnlyKeptFrames', () {
    final now = DateTime(2026, 12, 14, 12);

    Future<File> keptFile(String name, DateTime at) async {
      final file = File('${(await kept()).path}/$name')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1])
        ..setLastModifiedSync(at);
      return file;
    }

    test("drops the frames no post shows, once they're a day old", () async {
      const shown = 'https://s.example/b/frames/u1/0.jpg?X-Amz-Signature=a';
      const gone = 'https://s.example/b/frames/u9/0.jpg?X-Amz-Signature=a';
      const composing = 'https://s.example/b/frames/u8/0.jpg';
      final old = now.subtract(const Duration(days: 2));
      final kept1 = await keptFile(keptFrameName(shown), old);
      final dropped = await keptFile(keptFrameName(gone), old);
      // A video still being composed: its covers are in no post yet.
      final recent = await keptFile(
        keptFrameName(composing),
        now.subtract(const Duration(hours: 2)),
      );
      final half = await keptFile('${keptFrameName(shown)}.part', old);

      await keepOnlyKeptFrames(
        {'https://s.example/b/frames/u1/0.jpg?X-Amz-Signature=b'},
        now: now,
        folder: kept,
      );

      expect(kept1.existsSync(), isTrue, reason: 'signed again, same file');
      expect(dropped.existsSync(), isFalse);
      expect(recent.existsSync(), isTrue);
      expect(half.existsSync(), isFalse, reason: 'a write cut short');
    });

    test('without a folder yet, nothing to do', () async {
      await keepOnlyKeptFrames({}, now: now, folder: kept);
      expect((await kept()).existsSync(), isFalse);
    });
  });
}
