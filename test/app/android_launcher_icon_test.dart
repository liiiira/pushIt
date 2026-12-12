import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/app_info.dart';

/// pushIt's icon is the layers mark of the first onboarding page (A2): a
/// black Lucide "layers-2" on white. Android 8+ draws the adaptive icon,
/// older versions the PNGs, and notifications a white-only copy.
void main() {
  const res = 'android/app/src/main/res';
  // Lucide's layers-2, as the app draws it (LucideIcons100.layers2).
  const layersTop =
      'M13 13.74a2 2 0 0 1-2 0L2.5 8.87a1 1 0 0 1 0-1.74L11 2.26a2 2 0 0 '
      '1 2 0l8.5 4.87a1 1 0 0 1 0 1.74z';
  const layersBottom =
      'm20 14.285 1.5.845a1 1 0 0 1 0 1.74L13 21.74a2 2 0 0 '
      '1-2 0l-8.5-4.87a1 1 0 0 1 0-1.74l1.5-.845';

  String read(String path) => File('$res/$path').readAsStringSync();

  test('the adaptive icon is the black layers mark on white', () {
    final icon = read('mipmap-anydpi-v26/ic_launcher.xml');
    expect(icon, contains('@color/ic_launcher_background'));
    expect(icon, contains('@drawable/ic_launcher_foreground'));
    expect(icon, contains('<monochrome'), reason: 'themed icons, Android 13+');
    expect(read('values/ic_launcher_background.xml'), contains('#FFFFFF'));

    final foreground = read('drawable/ic_launcher_foreground.xml');
    expect(foreground, contains(layersTop));
    expect(foreground, contains(layersBottom));
    expect(foreground, contains('#141414'), reason: 'the text colour');
  });

  test('older Android versions get the mark as PNGs, at every density', () {
    for (final (density, size) in [
      ('mdpi', 48),
      ('hdpi', 72),
      ('xhdpi', 96),
      ('xxhdpi', 144),
      ('xxxhdpi', 192),
    ]) {
      final png = File('$res/mipmap-$density/ic_launcher.png')
          .readAsBytesSync();
      final header = ByteData.sublistView(png, 16, 24);
      expect(
        (header.getUint32(0), header.getUint32(4)),
        (size, size),
        reason: density,
      );
    }
  });

  test('notifications show a white-only layers mark, kept in release', () {
    expect(notificationIcon, '@drawable/ic_notification');
    final icon = read('drawable/ic_notification.xml');
    expect(icon, contains(layersTop));
    expect(icon, contains('#FFFFFFFF'));
    // Release builds drop resources only Dart names; keep the icon.
    expect(read('raw/keep.xml'), contains('@drawable/ic_notification'));
  });
}
