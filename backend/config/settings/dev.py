"""Local development: debug on, permissive hosts, an insecure fallback key."""

from config.settings.base import *

DEBUG = True
SECRET_KEY = SECRET_KEY or "dev-only-insecure-key"
ALLOWED_HOSTS = ALLOWED_HOSTS or ["localhost", "127.0.0.1", "10.0.2.2"]
