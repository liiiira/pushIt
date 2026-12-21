import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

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

  test('the manifest sees exactly the apps the app opens', () {
    // Android 11 and later hide an app the manifest's <queries> does not
    // name: the app would then open the website, or nothing, for it.
    final queries = RegExp(
      '<queries>(.*?)</queries>',
      dotAll: true,
    ).firstMatch(manifest)!.group(1)!;
    final listed = [
      for (final match in RegExp(
        r'<package android:name="([^"]+)"\s*/>',
      ).allMatches(queries))
        match.group(1)!,
    ];
    final opened = [
      for (final platform in PlatformId.values)
        ...platformAppPackages(platform),
    ];

    expect(listed.toSet(), opened.toSet());
    expect(listed, hasLength(listed.toSet().length), reason: 'twice');
  });

  test("G3's link opens in the platform's app, in its own task", () {
    final activity = File(
      'android/app/src/main/kotlin/app/pushit/pushit/MainActivity.kt',
    ).readAsStringSync();
    final openLink = RegExp(
      r'private fun openLink\(.*?\n    }\n',
      dotAll: true,
    ).firstMatch(activity)?.group(0);

    expect(activity, contains('"openLink" ->'));
    expect(openLink, isNotNull);
    expect(openLink, contains('Intent.ACTION_VIEW'));
    expect(openLink, contains('Intent.FLAG_ACTIVITY_NEW_TASK'));
  });
}
