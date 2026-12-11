import datetime as dt
import importlib
import urllib.request
import uuid
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import pytest
import time_machine
from botocore.exceptions import ClientError
from django.db import connection
from rest_framework.test import APIClient

from pushit.core.limits import MAX_VIDEO_SIZE_BYTES
from pushit.core.storage import ensure_bucket, storage_bucket, storage_client
from pushit.media.models import Upload, VideoAsset
from pushit.media.services import PART_SIZE_BYTES
from pushit.media.tasks import forget_unfinished_uploads
from tests.clients import signed_in
from tests.contract import assert_shape, case_file
from tests.media.clips import make_clip
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db(transaction=True)

UPLOADS = "/api/v1/uploads"


@pytest.fixture(autouse=True)
def _bucket() -> None:
    ensure_bucket()


@pytest.fixture(scope="module")
def clip(tmp_path_factory: pytest.TempPathFactory) -> bytes:
    return make_clip(Path(tmp_path_factory.mktemp("clips")) / "clip.mp4").read_bytes()


def start(client: APIClient, size: int, name: str = "clip.mp4") -> str:
    body = {"file_name": name, "size_bytes": size}
    response = client.post(UPLOADS, body, format="json")
    assert response.status_code == 201, response.json()
    return response.json()["id"]


def put(client: APIClient, upload_id: str, number: int, data: bytes) -> None:
    """As the phone does: asks for the link, then sends the part to storage."""
    response = client.post(
        f"{UPLOADS}/{upload_id}/parts", {"numbers": [number]}, format="json"
    )
    (part,) = response.json()["parts"]
    request = urllib.request.Request(  # noqa: S310
        part["url"], data=data, method="PUT", headers={"Content-Type": "video/mp4"}
    )
    with urllib.request.urlopen(request) as answer:  # noqa: S310
        assert answer.status == 200


def uploaded(client: APIClient, data: bytes) -> str:
    upload_id = start(client, len(data))
    put(client, upload_id, 1, data)
    return upload_id


def complete(client: APIClient, upload_id: str):
    return client.post(f"{UPLOADS}/{upload_id}/complete")


def is_stored(key: str) -> bool:
    try:
        storage_client().head_object(Bucket=storage_bucket(), Key=key)
    except ClientError:
        return False
    return True


def stored_frames(upload_id: str) -> list[str]:
    """The frames storage keeps for that upload's video."""
    found = storage_client().list_objects_v2(
        Bucket=storage_bucket(), Prefix=f"frames/{upload_id}/"
    )
    return sorted(item["Key"] for item in found.get("Contents", []))


def unsigned(video: dict) -> dict:
    """The answer without the signatures of its links, which carry the time."""
    frames = [{**frame, "url": frame["url"].split("?")[0]} for frame in video["frames"]]
    return {**video, "frames": frames}


def is_open(upload: Upload) -> bool:
    """Whether storage still keeps the parts of an unfinished upload."""
    found = storage_client().list_multipart_uploads(Bucket=storage_bucket())
    return upload.multipart_id in {u["UploadId"] for u in found.get("Uploads", [])}


class TestStart:
    def test_the_largest_video_has_the_parts_of_the_example(self, client) -> None:
        body = {"file_name": "studio_tour_p2.mp4", "size_bytes": 300_000_000}

        response = client.post(UPLOADS, body, format="json")

        assert response.status_code == 201
        assert_shape(response.json(), "uploads_create.json")
        assert response.json()["part_size_bytes"] == 8_388_608
        assert response.json()["part_count"] == 36

    @pytest.mark.parametrize(
        ("size", "count"),
        [(1, 1), (PART_SIZE_BYTES, 1), (PART_SIZE_BYTES + 1, 2)],
    )
    def test_the_last_part_takes_the_rest(self, client, size: int, count: int) -> None:
        body = {"file_name": "a.mp4", "size_bytes": size}

        assert client.post(UPLOADS, body, format="json").json()["part_count"] == count

    @pytest.mark.parametrize(
        ("body", "fields"),
        [
            ({"file_name": "", "size_bytes": 10}, {"file_name": ["blank"]}),
            ({"file_name": "   ", "size_bytes": 10}, {"file_name": ["blank"]}),
            ({"file_name": "a" * 256, "size_bytes": 10}, {"file_name": ["max_length"]}),
            ({"file_name": "a.mp4", "size_bytes": 0}, {"size_bytes": ["out_of_range"]}),
            (
                {"file_name": "a.mp4", "size_bytes": -1},
                {"size_bytes": ["out_of_range"]},
            ),
            (
                {"file_name": "a.mp4", "size_bytes": MAX_VIDEO_SIZE_BYTES + 1},
                {"size_bytes": ["out_of_range"]},
            ),
            ({"file_name": "a.mp4"}, {"size_bytes": ["required"]}),
            ({"size_bytes": 10}, {"file_name": ["required"]}),
        ],
    )
    def test_refused(self, client, body: dict, fields: dict) -> None:
        response = client.post(UPLOADS, body, format="json")

        assert response.status_code == 400
        error = response.json()["error"]
        assert (error["code"], error["fields"]) == ("validation", fields)
        assert not Upload.objects.exists()

    def test_the_size_limit_is_the_shared_one(self) -> None:
        for case in case_file("video_limits.json")["cases"]:
            assert case["max_size_bytes"] == MAX_VIDEO_SIZE_BYTES

    def test_needs_a_signed_in_user(self, api_client) -> None:
        body = {"file_name": "a.mp4", "size_bytes": 10}

        assert api_client.post(UPLOADS, body, format="json").status_code == 401


class TestParts:
    def test_gives_one_link_per_number(self, client) -> None:
        upload_id = start(client, PART_SIZE_BYTES * 2 + 5)
        now = dt.datetime.now(dt.UTC)

        response = client.post(
            f"{UPLOADS}/{upload_id}/parts", {"numbers": [1, 3]}, format="json"
        )

        assert response.status_code == 200
        assert_shape(response.json(), "uploads_parts.json")
        parts = response.json()["parts"]
        assert [part["number"] for part in parts] == [1, 3]
        for part in parts:
            assert parse_qs(urlsplit(part["url"]).query)["partNumber"] == [
                str(part["number"])
            ]
            assert dt.datetime.fromisoformat(part["expires_at"]) > now

    def test_a_link_takes_only_the_length_of_its_part(self, client) -> None:
        """Otherwise one link could store gigabytes."""
        upload_id = start(client, 10)

        response = client.post(
            f"{UPLOADS}/{upload_id}/parts", {"numbers": [1]}, format="json"
        )

        query = parse_qs(urlsplit(response.json()["parts"][0]["url"]).query)
        assert "content-length" in query["X-Amz-SignedHeaders"][0].split(";")

    @pytest.mark.parametrize(
        ("numbers", "code"),
        [
            ([], "out_of_range"),
            ([0], "out_of_range"),
            ([3], "out_of_range"),
            ([1, 3], "out_of_range"),
            (["x"], "invalid"),
            (None, "null"),
        ],
    )
    def test_refused(self, client, numbers: list | None, code: str) -> None:
        upload_id = start(client, PART_SIZE_BYTES + 1)

        response = client.post(
            f"{UPLOADS}/{upload_id}/parts", {"numbers": numbers}, format="json"
        )

        assert response.status_code == 400
        error = response.json()["error"]
        assert (error["code"], error["fields"]) == ("validation", {"numbers": [code]})


class TestProgress:
    def test_lists_the_parts_that_storage_has(self, client) -> None:
        upload_id = start(client, PART_SIZE_BYTES + 5)
        put(client, upload_id, 2, b"12345")

        response = client.get(f"{UPLOADS}/{upload_id}")

        assert response.status_code == 200
        assert_shape(response.json(), "uploads_get.json")
        assert response.json()["stored_parts"] == [{"number": 2, "size_bytes": 5}]

    def test_after_complete_every_part_is_stored(self, client, clip: bytes) -> None:
        upload_id = uploaded(client, clip)
        complete(client, upload_id)

        response = client.get(f"{UPLOADS}/{upload_id}")

        assert response.json()["stored_parts"] == [
            {"number": 1, "size_bytes": len(clip)}
        ]


class TestComplete:
    def test_gives_the_video(self, client, user, clip: bytes) -> None:
        upload_id = uploaded(client, clip)

        response = complete(client, upload_id)

        assert response.status_code == 201, response.json()
        assert_shape(response.json(), "uploads_complete.json")
        video = response.json()
        assert video["file_name"] == "clip.mp4"
        assert video["size_bytes"] == len(clip)
        assert (video["width"], video["height"]) == (320, 180)
        assert abs(video["duration_ms"] - 2000) < 150
        saved = VideoAsset.objects.get(user=user)
        assert str(saved.pk) == video["id"]
        assert is_stored(saved.storage_key)

    def test_gives_the_cover_choices_as_jpegs(self, client, clip: bytes) -> None:
        """Two seconds give two (docs/api/cases/cover_frames.json)."""
        upload_id = uploaded(client, clip)

        video = complete(client, upload_id).json()

        assert [frame["at_ms"] for frame in video["frames"]] == [0, 1000]
        for frame in video["frames"]:
            with urllib.request.urlopen(frame["url"]) as answer:  # noqa: S310
                assert answer.headers["Content-Type"] == "image/jpeg"
                assert answer.read().startswith(b"\xff\xd8")
        assert len(stored_frames(upload_id)) == 2

    def test_a_video_whose_frames_could_not_be_cut_has_none(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setattr("pushit.media.services.cut_frames", lambda *_: {})

        response = complete(client, uploaded(client, clip))

        assert (response.status_code, response.json()["frames"]) == (201, [])

    def test_a_frame_that_storage_refuses_is_left_out(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        real = _real("pushit.media.storage.put")

        def refuse_the_first(key: str, data: bytes, content_type: str) -> None:
            if key.endswith("/0.jpg"):
                raise ClientError({"Error": {"Code": "500"}}, "PutObject")
            real(key, data, content_type)

        monkeypatch.setattr("pushit.media.storage.put", refuse_the_first)

        response = complete(client, uploaded(client, clip))

        assert response.status_code == 201
        assert [frame["at_ms"] for frame in response.json()["frames"]] == [1000]

    def test_joins_several_parts_in_order(self, client, clip: bytes) -> None:
        # An MP4 can end with a "free" box of any size: it makes a second part.
        padding = PART_SIZE_BYTES
        data = clip + padding.to_bytes(4) + b"free" + bytes(padding - 8)
        upload_id = start(client, len(data))
        put(client, upload_id, 2, data[PART_SIZE_BYTES:])
        put(client, upload_id, 1, data[:PART_SIZE_BYTES])

        response = complete(client, upload_id)

        assert response.status_code == 201, response.json()
        key = VideoAsset.objects.get().storage_key
        stored = storage_client().get_object(Bucket=storage_bucket(), Key=key)
        assert stored["Body"].read() == data

    @pytest.mark.parametrize(
        ("name", "content_type"),
        [("clip.mp4", "video/mp4"), ("CLIP.MOV", "video/quicktime")],
    )
    def test_storage_knows_the_type_for_platforms_that_fetch_it(
        self, client, clip: bytes, name: str, content_type: str
    ) -> None:
        upload_id = start(client, len(clip), name)
        put(client, upload_id, 1, clip)
        complete(client, upload_id)

        key = VideoAsset.objects.get().storage_key
        head = storage_client().head_object(Bucket=storage_bucket(), Key=key)
        assert head["ContentType"] == content_type

    def test_can_be_repeated(self, client, clip: bytes) -> None:
        upload_id = uploaded(client, clip)
        first = complete(client, upload_id)

        second = complete(client, upload_id)

        assert second.status_code == 201
        assert unsigned(second.json()) == unsigned(first.json())
        assert VideoAsset.objects.count() == 1

    def test_goes_on_after_a_crash_between_joining_and_saving(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        upload_id = uploaded(client, clip)
        with monkeypatch.context() as patch:
            patch.setattr("pushit.media.services.probe", _crash)
            assert complete(client, upload_id).status_code == 500

        assert complete(client, upload_id).status_code == 201

    def test_storage_and_ffprobe_run_with_no_transaction_open(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """ffprobe may take a minute: no row stays locked that long."""
        upload_id = uploaded(client, clip)
        open_during = {}
        for name, target in [
            ("join", "pushit.media.storage.join_parts"),
            ("probe", "pushit.media.services.probe"),
            ("cut", "pushit.media.services.cut_frames"),
            ("put", "pushit.media.storage.put"),
        ]:
            monkeypatch.setattr(target, _noting(name, open_during, target))

        assert complete(client, upload_id).status_code == 201

        assert open_during == {
            "join": False,
            "probe": False,
            "cut": False,
            "put": False,
        }

    def test_two_calls_at_once_give_one_video(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        upload_id = uploaded(client, clip)
        second = []
        real = _real("pushit.media.services.probe")

        def probe_while_another_call_completes(url: str):
            monkeypatch.setattr("pushit.media.services.probe", real)
            second.append(complete(client, upload_id))
            return real(url)

        monkeypatch.setattr(
            "pushit.media.services.probe", probe_while_another_call_completes
        )

        first = complete(client, upload_id)

        assert (first.status_code, second[0].status_code) == (201, 201)
        assert unsigned(first.json()) == unsigned(second[0].json())
        assert VideoAsset.objects.count() == 1
        assert len(stored_frames(upload_id)) == 2

    def test_parts_another_call_joined_meanwhile_are_taken(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        upload_id = uploaded(client, clip)
        with monkeypatch.context() as patch:
            patch.setattr("pushit.media.services.probe", _crash)
            complete(client, upload_id)  # joined, then stopped
        real = _real("pushit.media.storage.exists")
        asked = []

        def not_yet_the_first_time(key: str) -> bool:
            asked.append(key)
            return len(asked) > 1 and real(key)

        monkeypatch.setattr("pushit.media.storage.exists", not_yet_the_first_time)

        assert complete(client, upload_id).status_code == 201

    @pytest.mark.parametrize("read_first", [False, True], ids=["before", "after"])
    def test_a_cancel_while_probing_wins(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch, read_first: bool
    ) -> None:
        """Before ffprobe reads the file, which the cancel deletes, or after."""
        upload_id = uploaded(client, clip)
        real = _real("pushit.media.services.probe")

        def probe_while_cancelled(url: str):
            found = real(url) if read_first else None
            assert client.delete(f"{UPLOADS}/{upload_id}").status_code == 204
            return found or real(url)

        monkeypatch.setattr("pushit.media.services.probe", probe_while_cancelled)

        assert complete(client, upload_id).status_code == 404
        assert not VideoAsset.objects.exists()
        assert not is_stored(f"videos/{upload_id}")

    def test_a_cancel_before_joining_wins(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """The cancel tells storage to forget the parts."""
        upload_id = uploaded(client, clip)
        real = _real("pushit.media.storage.join_parts")

        def join_once_cancelled(*args) -> None:
            assert client.delete(f"{UPLOADS}/{upload_id}").status_code == 204
            real(*args)

        monkeypatch.setattr("pushit.media.storage.join_parts", join_once_cancelled)

        assert complete(client, upload_id).status_code == 404
        assert not VideoAsset.objects.exists()

    def test_a_cancel_while_cutting_the_frames_wins_and_leaves_none(
        self, client, clip: bytes, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        upload_id = uploaded(client, clip)
        real = _real("pushit.media.services.cut_frames")

        def cut_then_cancelled(*args):
            frames = real(*args)
            assert client.delete(f"{UPLOADS}/{upload_id}").status_code == 204
            return frames

        monkeypatch.setattr("pushit.media.services.cut_frames", cut_then_cancelled)

        assert complete(client, upload_id).status_code == 404
        assert not VideoAsset.objects.exists()
        assert stored_frames(upload_id) == []

    def test_a_missing_part_is_refused_and_can_still_be_sent(
        self, client, clip: bytes
    ) -> None:
        upload_id = start(client, len(clip))
        refused = complete(client, upload_id)
        assert refused.status_code == 400
        assert refused.json()["error"]["fields"] == {"parts": ["mismatch"]}

        put(client, upload_id, 1, clip)

        assert complete(client, upload_id).status_code == 201

    def test_a_different_size_is_refused(self, client, clip: bytes) -> None:
        upload_id = start(client, len(clip) + 1)
        put(client, upload_id, 1, clip)

        response = complete(client, upload_id)

        assert response.status_code == 400
        error = response.json()["error"]
        assert (error["code"], error["fields"]) == (
            "validation",
            {"parts": ["mismatch"]},
        )
        assert not VideoAsset.objects.exists()

    def test_a_file_that_is_not_a_video_is_refused_each_time(self, client) -> None:
        upload_id = uploaded(client, b"not a video")

        for _ in range(2):
            response = complete(client, upload_id)
            assert response.status_code == 400
            error = response.json()["error"]
            assert (error["code"], error["fields"]) == (
                "validation",
                {"file": ["not_a_video"]},
            )
        assert not VideoAsset.objects.exists()


def _crash(_url: str) -> None:
    raise RuntimeError


def _real(target: str):
    module, name = target.rsplit(".", 1)
    return getattr(importlib.import_module(module), name)


def _noting(name: str, open_during: dict, target: str):
    """Calls the real function, noting whether a transaction is open."""
    real = _real(target)

    def noted(*args, **kwargs):
        open_during[name] = connection.in_atomic_block
        return real(*args, **kwargs)

    return noted


class TestCancel:
    def test_forgets_the_upload_and_its_parts(self, client) -> None:
        upload_id = start(client, 5)
        put(client, upload_id, 1, b"12345")
        upload = Upload.objects.get()
        assert is_open(upload)

        assert client.delete(f"{UPLOADS}/{upload_id}").status_code == 204

        assert client.get(f"{UPLOADS}/{upload_id}").status_code == 404
        assert not is_open(upload)

    def test_after_complete_the_video_stays(self, client, clip: bytes) -> None:
        """A post may already use it."""
        upload_id = uploaded(client, clip)
        complete(client, upload_id)

        assert client.delete(f"{UPLOADS}/{upload_id}").status_code == 204

        assert is_stored(VideoAsset.objects.get().storage_key)


class TestOtherUsers:
    def test_an_upload_of_someone_else_is_not_found(self, client) -> None:
        stranger = signed_in(UserFactory())
        path = f"{UPLOADS}/{start(client, 5)}"

        responses = [
            stranger.get(path),
            stranger.post(f"{path}/parts", {"numbers": [1]}, format="json"),
            stranger.post(f"{path}/complete"),
            stranger.delete(path),
            client.get(f"{UPLOADS}/{uuid.uuid4()}"),
        ]

        assert [r.status_code for r in responses] == [404] * 5
        assert {r.json()["error"]["code"] for r in responses} == {"not_found"}
        assert client.get(path).status_code == 200


class TestUnfinishedUploads:
    def test_after_24_hours_it_is_not_found(self, client) -> None:
        upload_id = start(client, 5)
        later = dt.datetime.now(dt.UTC) + dt.timedelta(hours=24, minutes=1)

        with time_machine.travel(later):
            assert client.get(f"{UPLOADS}/{upload_id}").status_code == 404

    def test_the_hourly_task_frees_the_storage(self, client, clip: bytes) -> None:
        old = Upload.objects.get(pk=start(client, 5))
        unreadable = Upload.objects.get(pk=uploaded(client, b"not a video"))
        complete(client, str(unreadable.pk))
        finished = uploaded(client, clip)
        complete(client, finished)
        Upload.objects.update(
            created_at=dt.datetime.now(dt.UTC) - dt.timedelta(hours=25)
        )
        recent = Upload.objects.get(pk=start(client, 5))

        forget_unfinished_uploads()

        assert set(Upload.objects.values_list("pk", flat=True)) == {
            uuid.UUID(finished),
            recent.pk,
        }
        assert not is_open(old)
        assert is_open(recent)
        assert not is_stored(unreadable.storage_key)
        assert is_stored(VideoAsset.objects.get().storage_key)


def test_deleting_the_user_deletes_the_stored_files(client, user, clip: bytes) -> None:
    upload_id = uploaded(client, clip)
    complete(client, upload_id)
    unfinished = Upload.objects.get(pk=start(client, 5))
    key = VideoAsset.objects.get().storage_key
    assert len(stored_frames(upload_id)) == 2

    user.delete()

    assert not is_stored(key)
    assert not is_open(unfinished)
    assert stored_frames(upload_id) == []
