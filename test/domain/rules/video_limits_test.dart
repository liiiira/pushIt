import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

void main() {
  test('the maximum file size is 300 MB, counted in powers of ten', () {
    expect(maxVideoSizeBytes, 300000000);
  });

  test("each platform's longest video, from its official docs", () {
    expect(
      {for (final p in PlatformId.values) p: maxDurationFor(p)},
      const {
        PlatformId.youtube: Duration(minutes: 3),
        PlatformId.instagram: Duration(minutes: 15),
        PlatformId.facebook: Duration(seconds: 90),
        PlatformId.tiktok: Duration(minutes: 10),
        PlatformId.threads: Duration(minutes: 5),
        PlatformId.linkedin: Duration(minutes: 10),
        PlatformId.bluesky: Duration(minutes: 10),
        PlatformId.x: Duration(minutes: 20),
      },
    );
  });
}
