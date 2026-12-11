"""What media asks of storage: multipart uploads, signed links and deletion."""

from botocore.exceptions import ClientError

from pushit.core.storage import storage_bucket, storage_client


def open_multipart(key: str, content_type: str) -> str:
    """Storage's id for the new upload."""
    answer = storage_client().create_multipart_upload(
        Bucket=storage_bucket(), Key=key, ContentType=content_type
    )
    return answer["UploadId"]


def part_url(
    key: str, multipart_id: str, *, number: int, size: int, seconds: int
) -> str:
    """Takes exactly size bytes: the length is signed, so a link cannot store more."""
    return storage_client().generate_presigned_url(
        "upload_part",
        Params={
            "Bucket": storage_bucket(),
            "Key": key,
            "UploadId": multipart_id,
            "PartNumber": number,
            "ContentLength": size,
        },
        ExpiresIn=seconds,
    )


def list_parts(key: str, multipart_id: str) -> list[dict]:
    """The parts storage has, in order. Under 1,000 parts, so one page."""
    answer = storage_client().list_parts(
        Bucket=storage_bucket(), Key=key, UploadId=multipart_id
    )
    return answer.get("Parts", [])


def join_parts(key: str, multipart_id: str, parts: list[dict]) -> None:
    storage_client().complete_multipart_upload(
        Bucket=storage_bucket(),
        Key=key,
        UploadId=multipart_id,
        MultipartUpload={
            "Parts": [
                {"PartNumber": part["PartNumber"], "ETag": part["ETag"]}
                for part in parts
            ]
        },
    )


def put(key: str, data: bytes, content_type: str) -> None:
    """For small files the server makes itself, such as frames."""
    storage_client().put_object(
        Bucket=storage_bucket(), Key=key, Body=data, ContentType=content_type
    )


def exists(key: str) -> bool:
    try:
        storage_client().head_object(Bucket=storage_bucket(), Key=key)
    except ClientError as error:
        if error.response["Error"]["Code"] in {"404", "NoSuchKey", "NotFound"}:
            return False
        raise
    return True


def download_url(key: str, *, seconds: int) -> str:
    return storage_client().generate_presigned_url(
        "get_object",
        Params={"Bucket": storage_bucket(), "Key": key},
        ExpiresIn=seconds,
    )


def delete(key: str, multipart_id: str = "") -> None:
    """Deletes the file and any unfinished upload. Can be repeated."""
    client = storage_client()
    if multipart_id:
        try:
            client.abort_multipart_upload(
                Bucket=storage_bucket(), Key=key, UploadId=multipart_id
            )
        except ClientError as error:
            if error.response["Error"]["Code"] != "NoSuchUpload":
                raise
    client.delete_object(Bucket=storage_bucket(), Key=key)
