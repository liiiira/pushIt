import 'package:pushit/domain/enums/platform_id.dart';

/// The Android packages of each platform's app, in the order assisted
/// posting tries them when it hands over a video (G2).
List<String> platformAppPackages(PlatformId platform) => switch (platform) {
  PlatformId.tiktok => const [
    'com.zhiliaoapp.musically',
    'com.ss.android.ugc.trill',
  ],
  PlatformId.instagram => const ['com.instagram.android'],
  PlatformId.youtube => const ['com.google.android.youtube'],
  PlatformId.facebook => const ['com.facebook.katana'],
  PlatformId.threads => const ['com.instagram.barcelona'],
  PlatformId.linkedin => const ['com.linkedin.android'],
  PlatformId.bluesky => const ['xyz.blueskyweb.app'],
  PlatformId.x => const ['com.twitter.android'],
};

/// Where assisted posting opens a platform (G2): its app or website.
Uri platformHomeUri(PlatformId platform) => Uri.https(switch (platform) {
  PlatformId.youtube => 'www.youtube.com',
  PlatformId.instagram => 'www.instagram.com',
  PlatformId.tiktok => 'www.tiktok.com',
  PlatformId.facebook => 'www.facebook.com',
  PlatformId.threads => 'www.threads.net',
  PlatformId.linkedin => 'www.linkedin.com',
  PlatformId.bluesky => 'bsky.app',
  PlatformId.x => 'x.com',
});
