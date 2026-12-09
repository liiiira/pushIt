"""Local development: debug on, permissive hosts, an insecure fallback key."""

from config.settings.local import *

DEBUG = True
SECRET_KEY = SECRET_KEY or "dev-only-insecure-key-not-for-production-use"
ALLOWED_HOSTS = ALLOWED_HOSTS or ["localhost", "127.0.0.1", "10.0.2.2"]
FIELD_ENCRYPTION_KEYS = FIELD_ENCRYPTION_KEYS or [
    "eT2KJmG9_HtAaO0pwBIlPZde21jOiqorMyrkQEMTsN4=",  # dev only
]

BILLING_SANDBOX = env.bool("BILLING_SANDBOX", default=True)
PLATFORMS_SANDBOX = env.bool("PLATFORMS_SANDBOX", default=True)
