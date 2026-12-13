"""The S3 client for video storage: any S3-compatible storage in production
(Cloudflare R2 planned, DigitalOcean Spaces on the demo server), moto locally.

Videos never pass through the API: the app uploads with presigned URLs
(docs/BACKEND.md §5). The buckets need no CORS rule, as no browser reaches
them, and no lifecycle rule, as the server deletes what it no longer needs
(docs/BACKEND.md §8). Uploads must send the video's Content-Type: moto drops
a form-urlencoded body.
"""

import functools

import boto3
from botocore.client import BaseClient, Config
from botocore.exceptions import ClientError
from django.conf import settings


@functools.cache
def storage_client() -> BaseClient:
    """One per process, built on first use: boto3's clients are thread-safe,
    and building one reads its whole service model again."""
    return boto3.client(
        "s3",
        endpoint_url=settings.S3_ENDPOINT_URL or None,
        region_name=settings.S3_REGION,
        aws_access_key_id=settings.S3_ACCESS_KEY_ID,
        aws_secret_access_key=settings.S3_SECRET_ACCESS_KEY,
        config=Config(
            signature_version="s3v4",
            s3={"addressing_style": "path"},
            # botocore 1.36 and later add CRC32 checksums to uploads (aws-chunked
            # with a trailer, CRC32 on multipart); R2 does not implement every
            # checksum mode, so only operations that require one send it. The
            # signed SHA-256 of each body still guards it.
            request_checksum_calculation="when_required",
            response_checksum_validation="when_required",
        ),
    )


def storage_bucket() -> str:
    return settings.S3_BUCKET


def ensure_bucket() -> None:
    """Creates the bucket when missing: for local runs and tests, never needed on R2."""
    client = storage_client()
    try:
        client.head_bucket(Bucket=storage_bucket())
    except ClientError:
        client.create_bucket(Bucket=storage_bucket())
