"""Cuts the cover choices of D6 out of an uploaded video, as small JPEGs.

The app shows them as the video's thumbnails and in the cover picker.
"""

import datetime as dt
import logging
import subprocess
from time import monotonic

from pushit.media.probe import UNTRUSTED_INPUT

logger = logging.getLogger(__name__)

COUNT = 6
# complete waits for the frames: the app gives up after 30 seconds, ffprobe
# runs first, and a phone's video may keep its index at the end of the file,
# which makes each seek slower.
BUDGET = dt.timedelta(seconds=12)

_JPEG = b"\xff\xd8"


def cover_frames(duration_ms: int) -> list[int]:
    """In ms: COUNT frames spread evenly from the start, in whole seconds,
    without repeats (docs/api/cases/cover_frames.json)."""
    seconds = duration_ms // 1000
    times = (seconds * i // COUNT * 1000 for i in range(COUNT))
    return list(dict.fromkeys(times))


def frame_key(video_key: str, at_ms: int) -> str:
    """Where a frame of the video stored at video_key (videos/<upload id>) is
    stored. The same each time, so two completes at once write the same files."""
    return f"frames/{video_key.removeprefix('videos/')}/{at_ms}.jpg"


def cut_frames(
    url: str, times_ms: list[int], *, budget: dt.timedelta = BUDGET
) -> dict[int, bytes]:
    """The JPEG at each time, by ms, 360 pixels on the short side and upright.

    One at a time, as the server is small. A frame that fails, or that the
    budget leaves no time for, is skipped: a video without frames is fine.
    """
    deadline = monotonic() + budget.total_seconds()
    frames = {}
    for at_ms in times_ms:
        left = deadline - monotonic()
        if left <= 0:
            logger.warning("No time left to cut frames from %d ms on.", at_ms)
            break
        if jpeg := _cut(url, at_ms, timeout=left):
            frames[at_ms] = jpeg
    return frames


def _cut(url: str, at_ms: int, *, timeout: float) -> bytes | None:
    command = [
        "ffmpeg",
        "-nostdin",
        *("-v", "error"),
        *UNTRUSTED_INPUT,
        *("-ss", f"{at_ms / 1000:.3f}"),
        *("-i", url),
        *("-frames:v", "1"),
        # ffmpeg turns sideways videos upright before the filter.
        *("-vf", "scale='if(gt(iw,ih),-2,360)':'if(gt(iw,ih),360,-2)'"),
        *("-q:v", "5"),
        *("-c:v", "mjpeg", "-f", "image2pipe", "pipe:1"),
    ]
    try:
        result = subprocess.run(  # noqa: S603 (fixed command; url is one argument)
            command, capture_output=True, check=True, timeout=timeout
        )
    except subprocess.SubprocessError:
        logger.warning("Could not cut the frame at %d ms.", at_ms, exc_info=True)
        return None
    if not result.stdout.startswith(_JPEG):
        logger.warning("No picture at %d ms.", at_ms)
        return None
    return result.stdout
