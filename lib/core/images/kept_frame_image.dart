import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// The phone's folder of kept frames.
Future<Directory> keptFramesFolder() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/kept_frames');

/// Forgets every kept frame, with the rest of the kept data at sign-out.
Future<void> clearKeptFrames({
  Future<Directory> Function() folder = keptFramesFolder,
}) async {
  try {
    final kept = await folder();
    if (kept.existsSync()) kept.deleteSync(recursive: true);
  } on Object {
    // Tried again at the next sign-out or start.
  }
}

Future<Uint8List> _download(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final response = await (await client.getUrl(uri)).close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    return await consolidateHttpClientResponseBytes(response);
  } finally {
    client.close();
  }
}

/// A video frame's picture (the D6 covers), kept on the phone once loaded,
/// so thumbnails still show offline. The same file signed again is the
/// same picture: it is neither downloaded nor decoded twice.
@immutable
final class KeptFrameImage extends ImageProvider<KeptFrameImage> {
  /// The folder and download are for tests.
  const new(this.url, {this.folder = keptFramesFolder, this.fetch = _download});

  final String url;
  final Future<Directory> Function() folder;
  final Future<Uint8List> Function(Uri uri) fetch;

  /// The file's place, without the link's signature.
  String get _name {
    final uri = Uri.parse(url);
    return '${uri.host}${uri.path}'.replaceAll(RegExp('[^A-Za-z0-9.-]'), '_');
  }

  @override
  Future<KeptFrameImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    KeptFrameImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _decode(key, decode),
    scale: 1,
    debugLabel: url,
  );

  Future<ui.Codec> _decode(
    KeptFrameImage key,
    ImageDecoderCallback decode,
  ) async {
    try {
      return await decode(
        await ui.ImmutableBuffer.fromUint8List(await bytes()),
      );
    } on Object {
      // Not kept and not reachable: tried again on the next build, once
      // the phone is back online.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  /// The kept copy, or else the download, which is then kept.
  @visibleForTesting
  Future<Uint8List> bytes() async {
    File? file;
    try {
      file = File('${(await folder()).path}/$_name');
      if (file.existsSync()) return await file.readAsBytes();
    } on Object {
      file = null; // No folder (tests): straight from the link.
    }
    final bytes = await fetch(Uri.parse(url));
    if (file != null) {
      try {
        file.parent.createSync(recursive: true);
        // Written aside first, so a half file is never read back.
        final part = await File('${file.path}.part').writeAsBytes(bytes);
        await part.rename(file.path);
      } on Object {
        // Shown anyway; kept at the next load.
      }
    }
    return bytes;
  }

  @override
  bool operator ==(Object other) =>
      other is KeptFrameImage && other._name == _name;

  @override
  int get hashCode => _name.hashCode;
}
