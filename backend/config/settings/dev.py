"""Local development: debug on, permissive hosts, an insecure fallback key."""

from config.settings.base import *

DEBUG = True
SECRET_KEY = SECRET_KEY or "dev-only-insecure-key-not-for-production-use"
ALLOWED_HOSTS = ALLOWED_HOSTS or ["localhost", "127.0.0.1", "10.0.2.2"]
BILLING_SANDBOX = env.bool("BILLING_SANDBOX", default=True)
PLATFORMS_SANDBOX = env.bool("PLATFORMS_SANDBOX", default=True)
S3_ENDPOINT_URL = S3_ENDPOINT_URL or "http://localhost:9000"
S3_REGION = "us-east-1"
S3_ACCESS_KEY_ID = S3_ACCESS_KEY_ID or "local"
S3_SECRET_ACCESS_KEY = S3_SECRET_ACCESS_KEY or "local"
FIELD_ENCRYPTION_KEYS = FIELD_ENCRYPTION_KEYS or [
    "eT2KJmG9_HtAaO0pwBIlPZde21jOiqorMyrkQEMTsN4=",  # dev only
]
