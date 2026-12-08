"""The video size limit, shared by media (uploads) and platforms (the platform
check), which may not import each other (docs/BACKEND.md §4). Every other
platform rule lives in pushit/platforms/. Also docs/api/cases/video_limits.json.
"""

# Bluesky's limit, the strictest (VIDEO_MAX_SIZE in its app, powers of ten).
# https://github.com/bluesky-social/social-app/blob/main/src/lib/constants.ts
MAX_VIDEO_SIZE_BYTES = 300_000_000
