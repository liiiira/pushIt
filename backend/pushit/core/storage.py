"""The S3 client for video storage: Cloudflare R2 in production, moto locally.

Videos never pass through the API: the app uploads with presigned URLs
(docs/BACKEND.md §5). Bucket lifecycle and CORS on R2 are set up by hand.
Uploads must send the video's Content-Type: moto drops a form-urlencoded body.
"""

import boto3
from botocore.client import BaseClient, Config
from botocore.exceptions import ClientError
from django.conf import settings


def storage_client() -> BaseClient:
    return boto3.client(
        "s3",
        endpoint_url=settings.S3_ENDPOINT_URL or None,
        region_name=settings.S3_REGION,
        aws_access_key_id=settings.S3_ACCESS_KEY_ID,
        aws_secret_access_key=settings.S3_SECRET_ACCESS_KEY,
        config=Config(signature_version="s3v4", s3={"addressing_style": "path"}),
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
