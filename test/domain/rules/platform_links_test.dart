import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

void main() {
  test('every platform has an https home link', () {
    for (final platform in PlatformId.values) {
      final uri = platformHomeUri(platform);
      expect(uri.scheme, 'https', reason: '$platform');
      expect(uri.host, isNotEmpty, reason: '$platform');
    }
    expect(platformHomeUri(PlatformId.tiktok).host, 'www.tiktok.com');
  });

  test("every platform names its Android app, TikTok's two editions", () {
    for (final platform in PlatformId.values) {
      expect(platformAppPackages(platform), isNotEmpty, reason: '$platform');
    }
    expect(platformAppPackages(PlatformId.tiktok), [
      'com.zhiliaoapp.musically',
      'com.ss.android.ugc.trill',
    ]);
  });
}
