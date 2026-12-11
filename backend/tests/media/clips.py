"""Small real videos, made with ffmpeg."""

import subprocess
from pathlib import Path


def ffmpeg(*arguments: str) -> None:
    subprocess.run(  # noqa: S603
        ["ffmpeg", "-v", "error", "-y", *arguments],  # noqa: S607
        check=True,
        timeout=60,
    )


def make_clip(path: Path, seconds: int = 2) -> Path:
    """320x180 video with sound. Its picture changes every frame."""
    ffmpeg(
        *("-f", "lavfi", "-i", f"testsrc=size=320x180:rate=10:duration={seconds}"),
        *("-f", "lavfi", "-i", f"sine=duration={seconds}"),
        *("-c:v", "mpeg4", "-c:a", "aac", str(path)),
    )
    return path
