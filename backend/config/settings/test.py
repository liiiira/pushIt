"""pytest: fast hashing, eager Celery, in-memory email."""

from config.settings.local import *

SECRET_KEY = SECRET_KEY or "test-only-insecure-key-not-for-production-use"
ALLOWED_HOSTS = ["testserver"]
FIELD_ENCRYPTION_KEYS = ["y3JSXq4wUiWs86pDWq8a_1f5Ps1fQjp8avdYbsLkPss="]  # tests only
PASSWORD_HASHERS = ["django.contrib.auth.hashers.MD5PasswordHasher"]
S3_BUCKET = "pushit-test"
EMAIL_BACKEND = "django.core.mail.backends.locmem.EmailBackend"

CELERY_TASK_ALWAYS_EAGER = True
CELERY_TASK_EAGER_PROPAGATES = True

BILLING_SANDBOX = True
PLATFORMS_SANDBOX = True

# Never a real push, whatever a developer's .env switches on for the dev
# server; tests that check what is sent set their own recording sender.
PUSH_SENDER = "pushit.activity.push.LogSender"
FCM_CREDENTIALS_FILE = ""

# Nor a real upload: YouTube is the sandbox's, and the tests of its adapter
# set their own keys and a fake Google.
YOUTUBE_CLIENT_ID = ""
YOUTUBE_CLIENT_SECRET = ""
META_APP_ID = ""
META_APP_SECRET = ""
META_LOGIN_CONFIG_ID = ""
BLUESKY_ENABLED = False
TIKTOK_CLIENT_KEY = ""
TIKTOK_CLIENT_SECRET = ""
TIKTOK_REDIRECT_URI = ""
TIKTOK_AUDITED = False
CAPTIONS_AI_URL = ""
CAPTIONS_AI_MODEL = ""
CAPTIONS_AI_KEY = ""

# One process, and nothing kept between runs.
CACHES = {"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
