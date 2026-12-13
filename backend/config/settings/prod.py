"""Production behind Caddy (HTTPS): every secret must come from the environment."""

from django.core.exceptions import ImproperlyConfigured

from config.settings.base import *

DEBUG = False
if not SECRET_KEY:
    raise ImproperlyConfigured("DJANGO_SECRET_KEY is required in production.")
if not FIELD_ENCRYPTION_KEYS:
    raise ImproperlyConfigured("FIELD_ENCRYPTION_KEYS is required in production.")
if not ALLOWED_HOSTS:
    raise ImproperlyConfigured("DJANGO_ALLOWED_HOSTS is required in production.")
if BILLING_SANDBOX:
    raise ImproperlyConfigured("BILLING_SANDBOX must be off in production.")
if PLATFORMS_SANDBOX:
    raise ImproperlyConfigured("PLATFORMS_SANDBOX must be off in production.")
if PUSH_SENDER.endswith(".FcmSender") and not FCM_CREDENTIALS_FILE:
    message = "FCM_CREDENTIALS_FILE is required when PUSH_SENDER is FcmSender."
    raise ImproperlyConfigured(message)
# The storage's endpoint, R2 or Spaces (docs/BACKEND.md §8): without it boto3
# would call Amazon S3.
if not S3_ENDPOINT_URL:
    raise ImproperlyConfigured("S3_ENDPOINT_URL is required in production.")
if not S3_ACCESS_KEY_ID:
    raise ImproperlyConfigured("S3_ACCESS_KEY_ID is required in production.")
if not S3_SECRET_ACCESS_KEY:
    raise ImproperlyConfigured("S3_SECRET_ACCESS_KEY is required in production.")
if not S3_BACKUP_BUCKET:
    raise ImproperlyConfigured("S3_BACKUP_BUCKET is required in production.")
# A provider sends only from an address on a domain it verified.
if EMAIL_BACKEND.endswith(".smtp.EmailBackend") and not env.str(
    "DEFAULT_FROM_EMAIL", default=""
):
    raise ImproperlyConfigured(
        "DEFAULT_FROM_EMAIL is required in production once EMAIL_URL is set."
    )

CSRF_TRUSTED_ORIGINS = [f"https://{host}" for host in ALLOWED_HOSTS]
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
# Rate limits count the client's address, which Caddy, the one proxy in front
# (the API publishes no port), puts last in X-Forwarded-For.
REST_FRAMEWORK = {**REST_FRAMEWORK, "NUM_PROXIES": 1}
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True

# Caddy (deploy/Caddyfile) redirects HTTP to HTTPS and sends HSTS, so Django
# does neither.
SILENCED_SYSTEM_CHECKS = ["security.W004", "security.W008"]
