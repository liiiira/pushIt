import 'package:equatable/equatable.dart';

/// An uploaded video that posts refer to.
final class VideoAsset extends Equatable {
  const new({
    required this.id,
    required this.fileName,
    required this.duration,
    required this.sizeBytes,
    required this.width,
    required this.height,
    this.frames = const [],
  });

  final String id;
  final String fileName;
  final Duration duration;
  final int sizeBytes;
  final int width;
  final int height;

  /// The stills the server cut when the upload completed, in time order:
  /// the cover choices of D6 (`coverFrames`). Fewer, or none, when cutting
  /// failed; none in the fake scenarios.
  final List<VideoFrame> frames;

  /// The frame to show for a cover at [at]: the one at that time, else the
  /// last one before it, else the first. Null when there are none.
  VideoFrame? frameAt(Duration at) =>
      frames.where((frame) => frame.at <= at).lastOrNull ?? frames.firstOrNull;

  VideoAsset copyWith({
    String? id,
    String? fileName,
    Duration? duration,
    int? sizeBytes,
    int? width,
    int? height,
    List<VideoFrame>? frames,
  }) => VideoAsset(
    id: id ?? this.id,
    fileName: fileName ?? this.fileName,
    duration: duration ?? this.duration,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    width: width ?? this.width,
    height: height ?? this.height,
    frames: frames ?? this.frames,
  );

  @override
  List<Object?> get props => [
    id,
    fileName,
    duration,
    sizeBytes,
    width,
    height,
    frames,
  ];
}

/// A still of a video, as a JPEG link (docs/API.md §4.5). The link is signed
/// and expires, so it may fail to load.
final class VideoFrame extends Equatable {
  const new({required this.at, required this.url});

  final Duration at;
  final String url;

  @override
  List<Object?> get props => [at, url];
}
