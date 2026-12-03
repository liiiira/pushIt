"""Small real videos, made with ffmpeg."""

import subprocess
from pathlib import Path


def ffmpeg(*arguments: str) -> None:
    subprocess.run(  # noqa: S603
        ["ffmpeg", "-v", "error", "-y", *arguments],  # noqa: S607
        check=True,
        timeout=60,
    )


def make_clip(path: Path) -> Path:
    """Two seconds of 320x180 video with sound."""
    ffmpeg(
        *("-f", "lavfi", "-i", "testsrc=size=320x180:rate=10:duration=2"),
        *("-f", "lavfi", "-i", "sine=duration=2"),
        *("-c:v", "mpeg4", "-c:a", "aac", str(path)),
    )
    return path
