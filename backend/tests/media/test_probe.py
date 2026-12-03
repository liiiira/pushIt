import datetime as dt
import subprocess
from pathlib import Path

import pytest

from pushit.core.errors import ValidationFailed
from pushit.media.probe import probe


def ffmpeg(*arguments: str) -> None:
    subprocess.run(  # noqa: S603
        ["ffmpeg", "-v", "error", "-y", *arguments],  # noqa: S607
        check=True,
        timeout=60,
    )


@pytest.fixture
def clip(tmp_path: Path) -> Path:
    """Two seconds of 320x180 video with sound."""
    path = tmp_path / "clip.mp4"
    ffmpeg(
        *("-f", "lavfi", "-i", "testsrc=size=320x180:rate=10:duration=2"),
        *("-f", "lavfi", "-i", "sine=duration=2"),
        *("-c:v", "mpeg4", "-c:a", "aac", str(path)),
    )
    return path


def test_reads_the_duration_and_the_size(clip: Path) -> None:
    probed = probe(str(clip))

    assert (probed.width, probed.height) == (320, 180)
    assert abs(probed.duration - dt.timedelta(seconds=2)) < dt.timedelta(
        milliseconds=150
    )


@pytest.mark.parametrize(
    ("rotation", "size"), [("90", (180, 320)), ("180", (320, 180)), ("270", (180, 320))]
)
def test_a_rotated_video_gives_the_size_it_is_shown_at(
    rotation: str, size: tuple[int, int], clip: Path, tmp_path: Path
) -> None:
    rotated = tmp_path / "rotated.mp4"
    ffmpeg("-display_rotation", rotation, "-i", str(clip), "-c", "copy", str(rotated))

    probed = probe(str(rotated))

    assert (probed.width, probed.height) == size


def test_a_file_that_is_not_a_video_is_refused(tmp_path: Path) -> None:
    path = tmp_path / "notes.mp4"
    path.write_bytes(b"not a video")

    with pytest.raises(ValidationFailed):
        probe(str(path))


def test_sound_without_a_picture_is_refused(tmp_path: Path) -> None:
    path = tmp_path / "sound.mp4"
    ffmpeg("-f", "lavfi", "-i", "sine=duration=1", "-c:a", "aac", str(path))

    with pytest.raises(ValidationFailed):
        probe(str(path))


def test_a_file_that_points_to_others_is_never_followed(
    clip: Path, tmp_path: Path
) -> None:
    """It could make the server read its own files or fetch internal addresses.

    ffprobe recognises this format by its content, whatever the file's name is.
    """
    script = tmp_path / "script.mp4"
    script.write_text(f"ffconcat version 1.0\nfile {clip.name}\nduration 2.0\n")

    with pytest.raises(ValidationFailed):
        probe(str(script))


def test_only_mp4_and_mov_are_read(clip: Path, tmp_path: Path) -> None:
    other = tmp_path / "other.mp4"
    ffmpeg("-i", str(clip), "-c:v", "mpeg4", "-f", "matroska", str(other))

    with pytest.raises(ValidationFailed):
        probe(str(other))


def test_a_slow_probe_is_refused(clip: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    def too_slow(*_: object, **__: object) -> None:
        raise subprocess.TimeoutExpired("ffprobe", 1)

    monkeypatch.setattr(subprocess, "run", too_slow)

    with pytest.raises(ValidationFailed):
        probe(str(clip))
