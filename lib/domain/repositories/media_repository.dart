import 'package:pushit/domain/entities/gallery_item.dart';
import 'package:pushit/domain/entities/upload_progress.dart';

/// Picking a video and the one upload in progress. Methods throw
/// `AppFailure`.
abstract interface class MediaRepository {
  /// Opens Android's photo picker, with no media permission (#130). `null`
  /// when the creator closes it without choosing.
  Future<GalleryItem?> pickVideo();

  /// Uploads a picked video. The stream ends after `Uploaded` or
  /// `UploadFailed`, or when [cancel] is called.
  Stream<UploadProgress> upload(String galleryItemId);

  Future<void> pause();

  Future<void> resume();

  Future<void> cancel();
}
