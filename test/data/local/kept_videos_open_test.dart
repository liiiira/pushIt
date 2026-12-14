import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/data/local/kept_videos.dart';
import 'package:pushit/domain/domain.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder; // fresh for each test
  late List<MethodCall> calls;
  late List<Uri> launched;
  late Object? answer; // what Android answers shareVideo with
  late bool hasApp; // what Android answers openApp with
  const channel = MethodChannel('app.pushit/assisted');

  setUp(() {
    folder = Directory.systemTemp.createTempSync('kept_videos_open');
    calls = [];
    launched = [];
    answer = 'app';
    hasApp = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (answer is Exception) throw answer! as Exception;
          return switch (call.method) {
            'openApp' || 'openLink' => hasApp,
            _ => answer,
          };
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    folder.deleteSync(recursive: true);
  });

  Future<KeptVideos> withCopyOf(String videoId) async {
    final kept = KeptVideos(
      folder: () async => Directory('${folder.path}/kept'),
      clock: FixedClock(DateTime(2026, 12, 12)),
      launch: (uri) async {
        launched.add(uri);
        return true;
      },
    );
    final picked = File('${folder.path}/clip.mov')..writeAsBytesSync([1]);
    await kept.keep(videoId, picked.path);
    return kept;
  }

  test("hands the copy to the platform's app, with the caption", () async {
    final kept = await withCopyOf('v1');

    final opened = await kept.open(
      PlatformId.tiktok,
      videoId: 'v1',
      caption: 'POV: the desk',
    );

    expect(opened, OpenedWith.app);
    expect(calls.single.method, 'shareVideo');
    expect(calls.single.arguments, {
      'path': '${folder.path}/kept/v1.mov',
      'packages': ['com.zhiliaoapp.musically', 'com.ss.android.ugc.trill'],
      'caption': 'POV: the desk',
    });
    expect(launched, isEmpty);
  });

  test("without the app, Android's share menu takes it", () async {
    answer = 'shareSheet';
    final kept = await withCopyOf('v1');

    expect(
      await kept.open(PlatformId.tiktok, videoId: 'v1'),
      OpenedWith.shareSheet,
    );
  });

  test("without a copy, the platform's app opens, without the video", () async {
    final kept = await withCopyOf('v1');

    final opened = await kept.open(PlatformId.tiktok, videoId: 'v2');

    expect(opened, OpenedWith.platformHome);
    expect(calls.single.method, 'openApp');
    expect(calls.single.arguments, {
      'packages': ['com.zhiliaoapp.musically', 'com.ss.android.ugc.trill'],
    });
    expect(launched, isEmpty, reason: 'not its website in its web view');
  });

  test('without a copy or the app, the website opens', () async {
    hasApp = false;
    final kept = await withCopyOf('v1');

    expect(await kept.open(PlatformId.tiktok), OpenedWith.platformHome);
    expect(launched, [Uri.parse('https://www.tiktok.com')]);
  });

  test('a hand-off Android refuses opens the platform instead', () async {
    answer = PlatformException(code: 'failed');
    final kept = await withCopyOf('v1');

    expect(
      await kept.open(PlatformId.tiktok, videoId: 'v1'),
      OpenedWith.platformHome,
    );
    expect(launched, [Uri.parse('https://www.tiktok.com')]);
  });

  group('openPage (G3, the link to the video)', () {
    final page = Uri.parse('https://www.tiktok.com/@me/video/1');

    test("opens it in the platform's app, in a task of its own", () async {
      final kept = await withCopyOf('v1');

      await kept.openPage(PlatformId.tiktok, page);

      expect(calls.single.method, 'openLink');
      expect(calls.single.arguments, {
        'url': 'https://www.tiktok.com/@me/video/1',
        'packages': ['com.zhiliaoapp.musically', 'com.ss.android.ugc.trill'],
      });
      expect(launched, isEmpty);
    });

    test('when Android cannot open it, it opens as before', () async {
      hasApp = false;
      final kept = await withCopyOf('v1');

      await kept.openPage(PlatformId.tiktok, page);

      expect(launched, [page]);
    });
  });
}
