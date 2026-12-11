"""Reads an uploaded video's duration and size with ffprobe."""

import datetime as dt
import json
import subprocess
from dataclasses import dataclass

from pushit.core.errors import ValidationFailed

_TIMEOUT_SECONDS = 60

# Uploads are not trusted. A file can be a playlist that makes ffprobe or ffmpeg
# fetch other addresses (SSRF), so only the MP4 and MOV reader and the protocols
# that the signed link needs are allowed. They go before the input.
UNTRUSTED_INPUT = (
    *("-format_whitelist", "mov,mp4,m4a,3gp,3g2,mj2"),
    *("-protocol_whitelist", "file,http,https,tcp,tls,crypto"),
)

_COMMAND = (
    "ffprobe",
    *("-v", "error"),
    *UNTRUSTED_INPUT,
    *("-select_streams", "v:0"),
    "-show_entries",
    "stream=width,height:stream_side_data=rotation:format=duration",
    *("-of", "json"),
)


@dataclass(frozen=True)
class ProbedVideo:
    duration: dt.timedelta
    # As shown: phones store portrait videos sideways, with a rotation.
    width: int
    height: int

    @property
    def duration_ms(self) -> int:
        return self.duration // dt.timedelta(milliseconds=1)


def probe(url: str) -> ProbedVideo:
    """Raises ValidationFailed when url is not a readable MP4 or MOV video."""
    try:
        result = subprocess.run(  # noqa: S603 (fixed command; url is one argument)
            [*_COMMAND, url],
            capture_output=True,
            check=True,
            text=True,
            timeout=_TIMEOUT_SECONDS,
        )
        found = json.loads(result.stdout)
        stream = found["streams"][0]
        duration = dt.timedelta(seconds=float(found["format"]["duration"]))
        width, height = int(stream["width"]), int(stream["height"])
    except (subprocess.SubprocessError, KeyError, IndexError, ValueError) as error:
        message = "The file is not a readable video."
        raise ValidationFailed(message, fields={"file": ["not_a_video"]}) from error
    if _is_sideways(stream):
        width, height = height, width
    return ProbedVideo(duration=duration, width=width, height=height)


def _is_sideways(stream: dict) -> bool:
    rotations = (
        float(data["rotation"])
        for data in stream.get("side_data_list", [])
        if "rotation" in data
    )
    return round(next(rotations, 0)) % 180 != 0
