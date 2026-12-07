import 'package:equatable/equatable.dart';

/// A video on the device, before upload. The photo picker gives no
/// duration or size in pixels: those come from the server once it is
/// uploaded (`VideoAsset`).
final class GalleryItem extends Equatable {
  const new({
    required this.id,
    required this.uri,
    required this.fileName,
    required this.sizeBytes,
    this.duration,
    this.width,
    this.height,
  });

  final String id;

  /// Where the file is on the device, to upload it: a `content://` or
  /// `file://` URI. A string, so the entity keeps its `const` constructor.
  final String uri;
  final String fileName;
  final Duration? duration;
  final int sizeBytes;
  final int? width;
  final int? height;

  GalleryItem copyWith({
    String? id,
    String? uri,
    String? fileName,
    Duration? Function()? duration,
    int? sizeBytes,
    int? Function()? width,
    int? Function()? height,
  }) => GalleryItem(
    id: id ?? this.id,
    uri: uri ?? this.uri,
    fileName: fileName ?? this.fileName,
    duration: duration != null ? duration() : this.duration,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    width: width != null ? width() : this.width,
    height: height != null ? height() : this.height,
  );

  @override
  List<Object?> get props => [
    id,
    uri,
    fileName,
    duration,
    sizeBytes,
    width,
    height,
  ];
}
