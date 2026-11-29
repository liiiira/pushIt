import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android names the app pushIt (launcher, permission prompt, G1)', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();

    expect(manifest, contains('android:label="pushIt"'));
  });
}
