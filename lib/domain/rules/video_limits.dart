import 'package:pushit/domain/enums/platform_id.dart';

/// The largest video pushIt accepts: 300 MB, counted in powers of ten.
///
/// Bluesky's limit (`VIDEO_MAX_SIZE` in its app, checked on 2 Dec 2026), the
/// strictest of the platforms. The server enforces the same value.
/// https://github.com/bluesky-social/social-app/blob/main/src/lib/constants.ts
const int maxVideoSizeBytes = 300000000;

/// The longest video each platform accepts as a short.
///
/// Each limit was checked on 2 Dec 2026 against the source above it.
Duration maxDurationFor(PlatformId platform) => switch (platform) {
  // Square or vertical videos only.
  // https://support.google.com/youtube/answer/15424877
  PlatformId.youtube => const Duration(minutes: 3),
  // Reels published through the API.
  // https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media/
  PlatformId.instagram => const Duration(minutes: 15),
  // Reels on a Page: 3 to 90 seconds.
  // https://developers.facebook.com/documentation/video-api/guides/reels-publishing
  PlatformId.facebook => const Duration(seconds: 90),
  // The most the API takes. Each creator has their own limit (3, 5 or 10
  // minutes), which the backend must read from creator_info before posting.
  // https://developers.tiktok.com/docs/en/content-posting-api-media-transfer-guide
  PlatformId.tiktok => const Duration(minutes: 10),
  // https://developers.facebook.com/documentation/threads/overview
  PlatformId.threads => const Duration(minutes: 5),
  // Page videos. The Videos API page says 30 minutes, next to the ad specs,
  // so the lower limit is the safe one.
  // https://www.linkedin.com/help/linkedin/answer/a1311816
  PlatformId.linkedin => const Duration(minutes: 10),
  // VIDEO_MAX_DURATION_MS in Bluesky's own app.
  // https://github.com/bluesky-social/social-app/blob/main/src/lib/constants.ts
  PlatformId.bluesky => const Duration(minutes: 10),
  // Accounts without Premium; Premium ones get 125 minutes.
  // https://docs.x.com/x-api/media/quickstart/best-practices
  PlatformId.x => const Duration(minutes: 20),
};
