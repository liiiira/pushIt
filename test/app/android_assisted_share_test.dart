import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Assisted posting hands a kept video to the platform's app (G2): the
/// manifest must share `files/assisted_videos` and see the apps that take a
/// video.
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  test('a FileProvider shares the kept videos', () {
    expect(
      manifest,
      contains(r'android:authorities="${applicationId}.assisted"'),
    );
    expect(manifest, contains('android:name=".AssistedVideoProvider"'));
    expect(manifest, contains('android:resource="@xml/assisted_paths"'));
    final paths = File('android/app/src/main/res/xml/assisted_paths.xml')
        .readAsStringSync();
    expect(
      paths,
      contains('<files-path name="assisted" path="assisted_videos/"'),
    );
  });

  test('the apps that take a video are visible (Android 11 and later)', () {
    expect(manifest, contains('android.intent.action.SEND'));
    expect(manifest, contains('android:mimeType="video/*"'));
  });
}
