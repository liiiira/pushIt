"""What dev and test share: the local services compose starts (moto for S3)."""

from config.settings.base import *

S3_ENDPOINT_URL = S3_ENDPOINT_URL or "http://localhost:9000"
S3_REGION = "us-east-1"
S3_ACCESS_KEY_ID = S3_ACCESS_KEY_ID or "local"
S3_SECRET_ACCESS_KEY = S3_SECRET_ACCESS_KEY or "local"
