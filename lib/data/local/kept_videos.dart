import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/domain/domain.dart';
import 'package:url_launcher/url_launcher.dart';

/// [AssistedVideoRepository]'s copies, in the app's private files
/// (`files/assisted_videos/<video id>.<extension>`), which the platform apps
/// read through a FileProvider (`AndroidManifest.xml`). `MainActivity`
/// hands one over on the `app.pushit/assisted` channel.
final class KeptVideos implements AssistedVideoRepository {
  /// The folder, clock and launcher are for tests.
  new({
    Future<Directory> Function()? folder,
    this._clock = const SystemClock(),
    Future<bool> Function(Uri uri)? launch,
  }) : _folder = folder ?? _defaultFolder,
       _launch = launch ?? _launchOutside;

  static const MethodChannel _channel = MethodChannel('app.pushit/assisted');

  /// How long a copy no post needs is kept: the composer may still use it.
  static const Duration grace = Duration(days: 1);

  final Future<Directory> Function() _folder;
  final Clock _clock;
  final Future<bool> Function(Uri uri) _launch;

  static Future<bool> _launchOutside(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  Future<OpenedWith> open(
    PlatformId platform, {
    String? videoId,
    String caption = '',
  }) async {
    final path = videoId == null ? null : await pathOf(videoId);
    if (path != null) {
      try {
        final answer = await _channel.invokeMethod<String>('shareVideo', {
          'path': path,
          'packages': platformAppPackages(platform),
          'caption': caption,
        });
        switch (answer) {
          case 'app':
            return OpenedWith.app;
          case 'shareSheet':
            return OpenedWith.shareSheet;
        }
      } on Object {
        // Android could not hand it over: the platform opens without it.
      }
    }
    // The platform's own app first: its website would open in that app's
    // web view, inside pushIt's task.
    try {
      final opened = await _channel.invokeMethod<bool>('openApp', {
        'packages': platformAppPackages(platform),
      });
      if (opened ?? false) return OpenedWith.platformHome;
    } on Object {
      // Android could not open it: the website instead.
    }
    try {
      await _launch(platformHomeUri(platform));
    } on Object {
      // The steps stay on screen; the creator can open the app by hand.
    }
    return OpenedWith.platformHome;
  }

  @override
  Future<void> openPage(PlatformId platform, Uri page) async {
    // Through MainActivity: url_launcher would start the platform's app
    // inside pushIt's task, as the TikTok hand-off once did.
    try {
      final opened = await _channel.invokeMethod<bool>('openLink', {
        'url': page.toString(),
        'packages': platformAppPackages(platform),
      });
      if (opened ?? false) return;
    } on Object {
      // Android could not open it: url_launcher instead.
    }
    try {
      await _launch(page);
    } on Object {
      // The steps stay on screen; the creator can open the app by hand.
    }
  }

  static Future<Directory> _defaultFolder() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/assisted_videos',
  );

  @override
  Future<void> keep(String videoId, String filePath) async {
    try {
      final source = File(filePath);
      if (!source.existsSync()) return;
      final folder = await _folder();
      folder.createSync(recursive: true);
      final dot = filePath.lastIndexOf('.');
      final extension = dot < filePath.lastIndexOf('/') || dot < 0
          ? 'mp4'
          : filePath.substring(dot + 1).toLowerCase();
      final target = '${folder.path}/${_safe(videoId)}.$extension';
      // Copied aside first, so a half copy is never handed to an app.
      final part = await source.copy('$target.part');
      await part.setLastModified(_clock.now());
      await part.rename(target);
    } on Object {
      // Best effort: without a copy, the creator picks from the gallery.
    }
  }

  @override
  Future<bool> has(String videoId) async => await pathOf(videoId) != null;

  /// The copy of [videoId], or `null` when this phone has none.
  Future<String?> pathOf(String videoId) async {
    try {
      final name = '${_safe(videoId)}.';
      for (final file in (await _folder()).listSync().whereType<File>()) {
        final base = file.uri.pathSegments.last;
        if (base.startsWith(name) && !base.endsWith('.part')) return file.path;
      }
    } on Object {
      // No folder yet: nothing kept.
    }
    return null;
  }

  @override
  Future<void> keepOnly(Set<String> videoIds) async {
    final keep = {for (final id in videoIds) _safe(id)};
    final cutoff = _clock.now().subtract(grace);
    try {
      for (final file in (await _folder()).listSync().whereType<File>()) {
        final base = file.uri.pathSegments.last;
        final dot = base.indexOf('.');
        final id = dot < 0 ? base : base.substring(0, dot);
        // A `.part` is a copy cut short: never handed out, so never kept.
        if (keep.contains(id) && !base.endsWith('.part')) continue;
        if (file.lastModifiedSync().isAfter(cutoff)) continue;
        file.deleteSync();
      }
    } on Object {
      // Tried again at the next change of the posts.
    }
  }

  @override
  Future<void> clear() async {
    try {
      final folder = await _folder();
      if (folder.existsSync()) folder.deleteSync(recursive: true);
    } on Object {
      // Tried again at the next sign-out or start.
    }
  }

  /// A video id as a file name: the API's ids are UUIDs already.
  static String _safe(String videoId) =>
      videoId.replaceAll(RegExp('[^A-Za-z0-9-]'), '_');
}
