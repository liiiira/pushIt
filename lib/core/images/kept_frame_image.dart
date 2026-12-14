import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// The phone's folder of kept frames.
Future<Directory> keptFramesFolder() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/kept_frames');

/// The file a frame is kept in: its link without the signature, which
/// changes each time the server signs the same file again.
String keptFrameName(String url) {
  final uri = Uri.parse(url);
  return '${uri.host}${uri.path}'.replaceAll(RegExp('[^A-Za-z0-9.-]'), '_');
}

/// Counts the clean-ups, so a download that ends after one is not kept.
int _clearings = 0;

/// Forgets every kept frame, with the rest of the kept data at sign-out.
Future<void> clearKeptFrames({
  Future<Directory> Function() folder = keptFramesFolder,
}) async {
  _clearings++;
  try {
    final kept = await folder();
    if (kept.existsSync()) kept.deleteSync(recursive: true);
  } on Object {
    // Tried again at the next sign-out or start.
  }
}

/// Deletes the kept frames of no link in [urls] once older than [grace]
/// (the covers of a video still being composed are in no post yet), and
/// any write cut short.
Future<void> keepOnlyKeptFrames(
  Set<String> urls, {
  required DateTime now,
  Future<Directory> Function() folder = keptFramesFolder,
  Duration grace = const Duration(days: 1),
}) async {
  final keep = {for (final url in urls) keptFrameName(url)};
  final cutoff = now.subtract(grace);
  try {
    final kept = await folder();
    if (!kept.existsSync()) return;
    for (final file in kept.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      try {
        if (keep.contains(name)) continue;
        if (file.lastModifiedSync().isAfter(cutoff)) continue;
        file.deleteSync();
      } on Object {
        // Gone already, or busy: the next change of the posts tries again.
      }
    }
  } on Object {
    // No folder to read: nothing kept.
  }
}

/// One client for every frame, so a long list reuses its connections
/// instead of opening one, and shaking hands, per thumbnail.
final HttpClient _client = HttpClient()
  ..connectionTimeout = const Duration(seconds: 15);

const Duration _stall = Duration(seconds: 15);

/// Downloads a frame. Fails when the server stays silent for [stall], before
/// answering or halfway through, so the thumbnail can be tried again.
@visibleForTesting
Future<Uint8List> downloadFrame(
  Uri uri, {
  HttpClient? client,
  Duration stall = _stall,
}) async {
  final request = await (client ?? _client).getUrl(uri);
  final response = await request.close().timeout(
    stall,
    onTimeout: () {
      request.abort();
      throw TimeoutException('No answer for $uri', stall);
    },
  );
  if (response.statusCode != HttpStatus.ok) {
    // Read to the end, so the connection serves the next frame.
    unawaited(
      response.drain<void>().timeout(stall).then((_) {}, onError: (_) {}),
    );
    throw HttpException('HTTP ${response.statusCode}', uri: uri);
  }
  final bytes = BytesBuilder(copy: false);
  await response.timeout(stall).forEach(bytes.add);
  return bytes.takeBytes();
}

Future<Uint8List> _download(Uri uri) => downloadFrame(uri);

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
  String get _name => keptFrameName(url);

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
    final clearings = _clearings; // before any wait
    File? file;
    try {
      file = File('${(await folder()).path}/$_name');
      if (file.existsSync()) return await file.readAsBytes();
    } on Object {
      file = null; // No folder (tests): straight from the link.
    }
    final bytes = await fetch(Uri.parse(url));
    // Signed out meanwhile: shown, but nothing of the account is kept.
    if (file != null && clearings == _clearings) {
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
