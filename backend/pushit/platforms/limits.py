"""Video limits, each checked on 2 Dec 2026 against the source above it.

Twin of lib/domain/rules/video_limits.dart. Both sides run
docs/api/cases/video_limits.json.
"""

import datetime as dt

from pushit.core.choices import Platform

# Bluesky's limit, the strictest (VIDEO_MAX_SIZE in its app, powers of ten).
# https://github.com/bluesky-social/social-app/blob/main/src/lib/constants.ts
MAX_VIDEO_SIZE_BYTES = 300_000_000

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
