import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android names the app pushIt (launcher, permission prompt, G1)', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();

    expect(manifest, contains('android:label="pushIt"'));
  });

  test(
    'Android backs up nothing: cached posts and tokens stay on the phone',
    () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );

      // Android 12 and later still move data to a new phone without them.
      final rules = File(
        'android/app/src/main/res/xml/data_extraction_rules.xml',
      ).readAsStringSync();
      for (final section in ['cloud-backup', 'device-transfer']) {
        final body = RegExp(
          '<$section>(.*?)</$section>',
          dotAll: true,
        ).firstMatch(rules)?.group(1);
        expect(body, isNotNull, reason: section);
        for (final domain in ['root', 'file', 'database', 'sharedpref']) {
          expect(
            body,
            contains('<exclude domain="$domain" path="." />'),
            reason: '$section, $domain',
          );
        }
      }
    },
  );
}
