import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:pushit/core/failures.dart';

/// A video the creator chose: `path` is a copy the app may read.
typedef PickedVideo = ({String path, String name, int sizeBytes});

/// Opens Android's photo picker, which needs no media permission (#130).
abstract interface class VideoPicker {
  /// `null` when the creator closes the picker without choosing.
  Future<PickedVideo?> pick();
}

/// Android's photo picker, through image_picker. Android 16 and later always
/// use it; earlier versions only once [ImagePickerAndroid] is told to.
final class PhotoPicker implements VideoPicker {
  /// [android] stands in for the device's picker in tests.
  new({ImagePickerAndroid? android})
    : _android = android ?? ImagePickerAndroid();

  final ImagePickerAndroid _android;

  @override
  Future<PickedVideo?> pick() async {
    _android.useAndroidPhotoPicker = true;
    try {
      final file = await _android.getVideo(source: ImageSource.gallery);
      if (file == null) return null;
      return (path: file.path, name: file.name, sizeBytes: await file.length());
    } on PlatformException catch (error) {
      throw UnknownFailure(error);
    }
  }
}
