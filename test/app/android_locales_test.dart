import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/l10n/generated/app_localizations.dart';

/// Android lists pushIt in its per-app language settings (Android 13+) only
/// with a locale config naming the app's languages (M10 of the demo check).
void main() {
  const res = 'android/app/src/main';

  test('the manifest points Android at the locale config', () {
    final manifest = File('$res/AndroidManifest.xml').readAsStringSync();

    expect(manifest, contains('android:localeConfig="@xml/locales_config"'));
  });

  test('the locale config names exactly the languages the app has', () {
    final config = File('$res/res/xml/locales_config.xml').readAsStringSync();
    final named = RegExp(r'<locale android:name="([^"]+)"')
        .allMatches(config)
        .map((m) => m.group(1))
        .toSet();

    expect(named, {
      for (final locale in AppLocalizations.supportedLocales)
        locale.toLanguageTag(),
    });
  });
}
