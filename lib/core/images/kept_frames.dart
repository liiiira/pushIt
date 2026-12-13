import 'package:pushit/core/clock.dart';
import 'package:pushit/core/images/kept_frame_image.dart';

/// The frames the phone keeps for thumbnails offline ([KeptFrameImage]),
/// as `KeptDataCoordinator` prunes and clears them. Best effort.
abstract interface class KeptFrames {
  /// Deletes the kept frames of no link in [urls], once a day old.
  Future<void> keepOnly(Set<String> urls);

  /// Deletes every kept frame: when nobody is signed in.
  Future<void> clear();
}

/// [KeptFrames] in the app's support folder.
final class DeviceKeptFrames implements KeptFrames {
  const new({required this._clock});

  final Clock _clock;

  @override
  Future<void> keepOnly(Set<String> urls) =>
      keepOnlyKeptFrames(urls, now: _clock.now());

  @override
  Future<void> clear() => clearKeptFrames();
}
