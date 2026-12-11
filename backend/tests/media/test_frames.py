import datetime as dt
import json
import subprocess
from pathlib import Path

import pytest

from pushit.media.frames import cover_frames, cut_frames
from tests.contract import case_file
from tests.media.clips import ffmpeg, make_clip

JPEG = b"\xff\xd8"


@pytest.mark.parametrize(
    "case", case_file("cover_frames.json")["cases"], ids=lambda case: case["name"]
)
def test_the_cover_choices_are_the_shared_ones(case: dict) -> None:
    assert cover_frames(case["duration_ms"]) == case["frames_ms"]


@pytest.fixture(scope="module")
def clip(tmp_path_factory: pytest.TempPathFactory) -> Path:
    return make_clip(tmp_path_factory.mktemp("clips") / "clip.mp4", seconds=6)


def size_of(jpeg: bytes, tmp_path: Path) -> tuple[int, int]:
    path = tmp_path / "frame.jpg"
    path.write_bytes(jpeg)
    found = subprocess.run(  # noqa: S603
        [
            *("ffprobe", "-v", "error", "-select_streams", "v:0"),
            *("-show_entries", "stream=width,height", "-of", "json", str(path)),
        ],
        capture_output=True,
        check=True,
        text=True,
    )
    stream = json.loads(found.stdout)["streams"][0]
    return stream["width"], stream["height"]


def test_cuts_a_jpeg_at_each_time(clip: Path) -> None:
    frames = cut_frames(str(clip), [0, 2000, 5000])

    assert sorted(frames) == [0, 2000, 5000]
    assert all(jpeg.startswith(JPEG) for jpeg in frames.values())
    assert len({*frames.values()}) == 3, "each time shows its own picture"


def test_the_short_side_is_360_pixels(clip: Path, tmp_path: Path) -> None:
    frames = cut_frames(str(clip), [0])

    assert size_of(frames[0], tmp_path) == (640, 360)


def test_a_sideways_video_gives_upright_frames(clip: Path, tmp_path: Path) -> None:
    """Phones store portrait videos sideways, with a rotation."""
    rotated = tmp_path / "rotated.mp4"
    ffmpeg("-display_rotation", "90", "-i", str(clip), "-c", "copy", str(rotated))

    frames = cut_frames(str(rotated), [0])

    assert size_of(frames[0], tmp_path) == (360, 640)


def test_a_time_that_gives_no_picture_is_skipped(clip: Path) -> None:
    assert sorted(cut_frames(str(clip), [0, 60_000])) == [0]


def test_a_file_that_is_not_a_video_gives_none(tmp_path: Path) -> None:
    path = tmp_path / "notes.mp4"
    path.write_bytes(b"not a video")

    assert cut_frames(str(path), [0]) == {}


def test_a_file_that_points_to_others_is_never_followed(
    clip: Path, tmp_path: Path
) -> None:
    """The same guard as ffprobe's (test_probe.py)."""
    (tmp_path / "other.mp4").write_bytes(clip.read_bytes())
    script = tmp_path / "script.mp4"
    script.write_text("ffconcat version 1.0\nfile other.mp4\nduration 2.0\n")

    assert cut_frames(str(script), [0]) == {}


def test_a_slow_frame_is_skipped(clip: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    real = subprocess.run

    def slow_at_one_second(command: list[str], **options: object):
        if command[command.index("-ss") + 1] == "1.000":
            raise subprocess.TimeoutExpired(command, 1)
        return real(command, **options)

    monkeypatch.setattr(subprocess, "run", slow_at_one_second)

    assert sorted(cut_frames(str(clip), [0, 1000, 2000])) == [0, 2000]


class TestBudget:
    """complete waits for the frames: they share one budget, well under the
    app's 30-second timeout."""

    @pytest.fixture
    def runs(self, monkeypatch: pytest.MonkeyPatch) -> list[float]:
        timeouts = []
        clock = [100.0]

        def run_for_four_seconds(command: list[str], **options: float):
            timeouts.append(options["timeout"])
            clock[0] += 4
            return subprocess.CompletedProcess(command, 0, stdout=JPEG + b"...")

        monkeypatch.setattr(subprocess, "run", run_for_four_seconds)
        monkeypatch.setattr("pushit.media.frames.monotonic", lambda: clock[0])
        return timeouts

    def test_each_frame_gets_what_is_left(self, runs: list[float]) -> None:
        frames = cut_frames("clip.mp4", [0, 1000, 2000, 4000])

        assert runs == [12, 8, 4]
        assert sorted(frames) == [0, 1000, 2000]

    def test_none_once_it_is_spent(self, runs: list[float]) -> None:
        assert cut_frames("clip.mp4", [0], budget=dt.timedelta(0)) == {}
        assert runs == []
