"""What each platform takes: the longest video and the longest text.

Twin of lib/domain/rules/video_limits.dart (checked on 2 Dec 2026) and
caption_limits.dart (28 Dec 2026), which give each caption limit's source.
Both sides run docs/api/cases/video_limits.json and caption_limits.json. The
size limit is in core.limits, as media needs it too.
"""

import datetime as dt

from pushit.core.choices import Platform

_MAX_DURATIONS = {
    # Square or vertical videos only.
    # https://support.google.com/youtube/answer/15424877
    Platform.YOUTUBE: dt.timedelta(minutes=3),
    # Reels published through the API: "IG User Media" in Meta's documentation,
    # https://developers.facebook.com/docs/instagram-platform/
    Platform.INSTAGRAM: dt.timedelta(minutes=15),
    # The most the API takes; each creator has their own limit (creator_info).
    # https://developers.tiktok.com/docs/en/content-posting-api-media-transfer-guide
    Platform.TIKTOK: dt.timedelta(minutes=10),
    # Reels on a Page: "Reels Publishing API" in Meta's documentation,
    # https://developers.facebook.com/documentation/video-api/guides/reels-publishing
    Platform.FACEBOOK: dt.timedelta(seconds=90),
    # https://developers.facebook.com/documentation/threads/overview
    Platform.THREADS: dt.timedelta(minutes=5),
    # Page videos; the Videos API page says 30 minutes, next to the ad specs.
    # https://www.linkedin.com/help/linkedin/answer/a1311816
    Platform.LINKEDIN: dt.timedelta(minutes=10),
    # VIDEO_MAX_DURATION_MS in Bluesky's app (same file as the size above).
    Platform.BLUESKY: dt.timedelta(minutes=10),
    # Accounts without Premium.
    # https://docs.x.com/x-api/media/quickstart/best-practices
    Platform.X: dt.timedelta(minutes=20),
}


def max_duration_for(platform: Platform) -> dt.timedelta:
    """The longest video the platform accepts as a short."""
    return _MAX_DURATIONS[platform]


_MAX_CAPTION_LENGTHS = {
    Platform.YOUTUBE: 5000,
    Platform.INSTAGRAM: 2200,
    Platform.TIKTOK: 2200,
    Platform.FACEBOOK: 63206,
    Platform.THREADS: 500,
    Platform.LINKEDIN: 3000,
    Platform.BLUESKY: 300,
    Platform.X: 280,
}


def max_caption_length_for(platform: Platform) -> int:
    """The longest text the platform takes with a video, by caption_length."""
    return _MAX_CAPTION_LENGTHS[platform]


def caption_length(text: str, platform: Platform) -> int:
    """In code points; in UTF-16 units for TikTok, where an emoji is two."""
    if platform == Platform.TIKTOK:
        return len(text.encode("utf-16-le", "surrogatepass")) // 2
    return len(text)
