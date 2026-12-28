import 'package:pushit/domain/entities/platform_check_issue.dart';
import 'package:pushit/domain/enums/platform_id.dart';

/// The longest text each platform takes with a video, counted by
/// [captionLength]. A longer one would be cut or refused there, so the
/// platform check (D8) stops it first.
///
/// Each limit was checked on 28 Dec 2026 against the source above it.
int maxCaptionLengthFor(PlatformId platform) => switch (platform) {
  // https://developers.google.com/youtube/v3/docs/videos#snippet.description
  PlatformId.youtube => 5000,
  // https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media/
  PlatformId.instagram => 2200,
  // In UTF-16 units: see [captionLength].
  // https://developers.tiktok.com/doc/content-posting-api-reference-direct-post
  PlatformId.tiktok => 2200,
  // The figure reported everywhere; no page of Meta's gives one.
  PlatformId.facebook => 63206,
  // https://developers.facebook.com/docs/threads/overview
  PlatformId.threads => 500,
  // LinkedIn's Posts API gives no figure; this is the one Buffer applies.
  // https://developers.buffer.com/guides/character-limits.md
  PlatformId.linkedin => 3000,
  // MAX_GRAPHEME_LENGTH in Bluesky's own app.
  // https://github.com/bluesky-social/social-app/blob/main/src/lib/constants.ts
  PlatformId.bluesky => 300,
  // Accounts without Premium. X counts emoji and some scripts as 2 and any
  // link as 23, which its adapter has to do when it comes.
  // https://docs.x.com/fundamentals/counting-characters
  PlatformId.x => 280,
};

/// How long [platform] finds [text]: in Unicode code points, as the server's
/// `len`. TikTok counts UTF-16 units, so an emoji is two.
int captionLength(String text, PlatformId platform) =>
    platform == PlatformId.tiktok ? text.length : text.runes.length;

/// The issue with [text] on [platform], or `null` when it fits.
CaptionTooLong? captionIssueFor(String text, PlatformId platform) {
  final limit = maxCaptionLengthFor(platform);
  final actual = captionLength(text, platform);
  if (actual <= limit) return null;
  return CaptionTooLong(platform: platform, limit: limit, actual: actual);
}
