import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/app_info.dart';

void main() {
  test('the app version matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)?.group(1);

    expect(appVersion, version);
  });

  test('a release changes the version in pubspec.yaml only', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1)!;
    final written = RegExp('(?<![\\d.])${RegExp.escape(version)}(?![\\d])');

    final copies = [
      for (final folder in ['lib', 'test'])
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              written.hasMatch(file.readAsStringSync()))
            file.path,
    ];

    expect(copies, isEmpty, reason: 'use appVersion instead');
  });
}
