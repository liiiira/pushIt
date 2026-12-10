import urllib.request
import uuid
from pathlib import Path
from typing import Any

from pushit.core.storage import ensure_bucket, storage_bucket, storage_client


def test_a_presigned_put_stores_the_bytes() -> None:
    ensure_bucket()
    client = storage_client()
    url = client.generate_presigned_url(
        "put_object",
        Params={"Bucket": storage_bucket(), "Key": "tests/clip.mp4"},
        ExpiresIn=300,
    )

    # Send a real content type: moto reads a form-urlencoded body (urllib's and
    # curl's default) as a form and stores 0 bytes. R2 stores it either way.
    request = urllib.request.Request(  # noqa: S310
        url, data=b"0123456789", method="PUT", headers={"Content-Type": "video/mp4"}
    )
    with urllib.request.urlopen(request) as response:  # noqa: S310
        assert response.status == 200

    head = client.head_object(Bucket=storage_bucket(), Key="tests/clip.mp4")
    assert head["ContentLength"] == 10


def test_ensure_bucket_can_run_twice() -> None:
    ensure_bucket()
    ensure_bucket()

    names = [b["Name"] for b in storage_client().list_buckets()["Buckets"]]
    assert storage_bucket() in names


def test_ensure_bucket_creates_a_missing_bucket(settings: Any) -> None:
    settings.S3_BUCKET = f"pushit-test-{uuid.uuid4().hex[:12]}"
    client = storage_client()

    ensure_bucket()

    try:
        client.head_bucket(Bucket=settings.S3_BUCKET)
    finally:
        client.delete_bucket(Bucket=settings.S3_BUCKET)


def test_the_server_s_uploads_send_no_sdk_checksum(tmp_path: Path) -> None:
    """botocore 1.36 and later stream uploads as aws-chunked with a CRC32
    trailer, and ask for CRC32 on multipart; R2 does not implement every
    checksum mode, so the backups upload as before."""
    ensure_bucket()
    client = storage_client()
    sent: list[dict[str, str]] = []

    def record(request: Any, **_: Any) -> None:
        sent.append(
            {name.lower(): str(value) for name, value in request.headers.items()}
        )

    dump = tmp_path / "dump"
    dump.write_bytes(b"0123456789")
    client.meta.events.register("before-send", record)
    try:
        client.upload_file(str(dump), storage_bucket(), "tests/dump")
        client.create_multipart_upload(Bucket=storage_bucket(), Key="tests/clip.mp4")
    finally:
        client.meta.events.unregister("before-send", record)

    assert len(sent) == 2
    for headers in sent:
        assert "x-amz-sdk-checksum-algorithm" not in headers
        assert "x-amz-checksum-algorithm" not in headers
        assert "aws-chunked" not in headers.get("content-encoding", "")


def test_every_call_shares_one_client() -> None:
    """Building a client reads its configuration again: a 300 MB upload asked
    for 36 of them, one per part link."""
    assert storage_client() is storage_client()
