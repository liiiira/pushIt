import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/video_picker.dart';

/// The device's picker: gives [file], or throws [error]. Keeps whether the
/// photo picker was on at each call.
final class _Android extends ImagePickerAndroid {
  XFile? file;
  PlatformException? error;
  final List<(ImageSource, bool)> calls = [];

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async {
    calls.add((source, useAndroidPhotoPicker));
    if (error case final error?) throw error;
    return file;
  }
}

void main() {
  late Directory folder; // fresh for each test
  late _Android android; // fresh for each test

  setUp(() {
    folder = Directory.systemTemp.createTempSync('pushit_picker_test');
    android = _Android();
  });

  tearDown(() => folder.deleteSync(recursive: true));

  test('gives the chosen video, from the photo picker', () async {
    final video = File('${folder.path}/clip.mp4')..writeAsBytesSync([1, 2, 3]);
    android.file = XFile(video.path);

    final picked = await PhotoPicker(android: android).pick();

    expect(picked, (path: video.path, name: 'clip.mp4', sizeBytes: 3));
    expect(android.calls, [(ImageSource.gallery, true)]);
  });

  test('closing the picker gives null', () async {
    expect(await PhotoPicker(android: android).pick(), isNull);
  });

  test('a picker that fails is an unknown failure', () async {
    android.error = PlatformException(code: 'photo_access_denied');

    await expectLater(
      PhotoPicker(android: android).pick(),
      throwsA(isA<UnknownFailure>()),
    );
  });
}
