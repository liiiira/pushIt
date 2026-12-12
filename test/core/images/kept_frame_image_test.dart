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
}
