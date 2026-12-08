"""pytest: fast hashing, eager Celery, in-memory email."""

from config.settings.base import *

SECRET_KEY = SECRET_KEY or "test-only-insecure-key-not-for-production-use"
ALLOWED_HOSTS = ["testserver"]
S3_ENDPOINT_URL = S3_ENDPOINT_URL or "http://localhost:9000"
S3_REGION = "us-east-1"
S3_ACCESS_KEY_ID = S3_ACCESS_KEY_ID or "local"
S3_SECRET_ACCESS_KEY = S3_SECRET_ACCESS_KEY or "local"
S3_BUCKET = "pushit-test"
FIELD_ENCRYPTION_KEYS = ["y3JSXq4wUiWs86pDWq8a_1f5Ps1fQjp8avdYbsLkPss="]  # tests only
PASSWORD_HASHERS = ["django.contrib.auth.hashers.MD5PasswordHasher"]
EMAIL_BACKEND = "django.core.mail.backends.locmem.EmailBackend"
CELERY_TASK_ALWAYS_EAGER = True
BILLING_SANDBOX = True
PLATFORMS_SANDBOX = True
CELERY_TASK_EAGER_PROPAGATES = True

# One process, and nothing kept between runs.
CACHES = {"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
