import urllib.request
import uuid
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


def test_every_call_shares_one_client() -> None:
    """Building a client reads its configuration again: a 300 MB upload asked
    for 36 of them, one per part link."""
    assert storage_client() is storage_client()
