"""Settings shared by every environment; secrets and hosts come from the environment."""

import datetime as dt
from pathlib import Path

import environ
from celery.schedules import crontab
from django.core.exceptions import ImproperlyConfigured

BASE_DIR = Path(__file__).resolve().parent.parent.parent

env = environ.Env()
if (BASE_DIR / ".env").exists():
    environ.Env.read_env(BASE_DIR / ".env")

SECRET_KEY = env.str("DJANGO_SECRET_KEY", default="")
DEBUG = env.bool("DJANGO_DEBUG", default=False)
ALLOWED_HOSTS = env.list("DJANGO_ALLOWED_HOSTS", default=[])

INSTALLED_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "rest_framework",
    "drf_spectacular",
    "rest_framework_simplejwt.token_blacklist",
    "pushit.core",
    "pushit.users",
    "pushit.accounts",
    "pushit.billing",
    "pushit.activity",
    "pushit.media",
    "pushit.posts",
    "pushit.publishing",
    "pushit.captions",
]

AUTH_USER_MODEL = "users.User"

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "config.urls"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

WSGI_APPLICATION = "config.wsgi.application"

DATABASES = {
    "default": env.db(
        "DATABASE_URL", default="postgres://pushit:pushit@localhost:5432/pushit"
    ),
}

LANGUAGE_CODE = "en-us"
TIME_ZONE = "UTC"
USE_I18N = True
USE_TZ = True

STATIC_URL = "static/"
STATIC_ROOT = BASE_DIR / "staticfiles"

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

REST_FRAMEWORK = {
    "DEFAULT_RENDERER_CLASSES": ["rest_framework.renderers.JSONRenderer"],
    "DEFAULT_PARSER_CLASSES": ["rest_framework.parsers.JSONParser"],
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.IsAuthenticated"],
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "rest_framework_simplejwt.authentication.JWTAuthentication",
    ],
    "EXCEPTION_HANDLER": "pushit.core.errors.api_exception_handler",
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    # The app waits 60 s too (resendCooldown in auth_validators.dart). "auth"
    # is per address, shared by sign-in, register, Google and password reset.
    "DEFAULT_THROTTLE_RATES": {
        "verification": "1/min",
        "feedback": "10/hour",
        "auth": "20/min",
    },
}

# The app's tokens (docs/API.md §1-2): a short access token and a rotating refresh.
SIMPLE_JWT = {
    "ACCESS_TOKEN_LIFETIME": dt.timedelta(minutes=15),
    "REFRESH_TOKEN_LIFETIME": dt.timedelta(days=30),
    "ROTATE_REFRESH_TOKENS": True,
    "BLACKLIST_AFTER_ROTATION": True,
    "AUTH_HEADER_TYPES": ("Bearer",),
    "USER_ID_FIELD": "id",
}

# OpenAPI schema, committed as backend/openapi.yaml (docs/CONVENTIONS.md §11).
SPECTACULAR_SETTINGS = {
    "TITLE": "pushIt API",
    "DESCRIPTION": "Generated from the code; the contract is docs/API.md.",
    "VERSION": "1",
    "SERVE_INCLUDE_SCHEMA": False,
    "COMPONENT_SPLIT_REQUEST": True,
    "ENUM_NAME_OVERRIDES": {
        "PlatformEnum": "pushit.core.choices.Platform",
        # An account's mode and a deletion step's method share these values.
        "ModeEnum": "pushit.core.choices.AccountMode",
        "EditOutcomeEnum": "pushit.publishing.choices.EditOutcome",
        "DeletionOutcomeEnum": "pushit.publishing.choices.DeletionOutcome",
        # A post's TikTok privacy and the choices a TikTok account offers.
        "PrivacyEnum": "pushit.platforms.choices.TikTokPrivacy",
    },
}

# The audiences of the Google ID tokens we accept: the Web OAuth client id the
# app asks Google for (its GOOGLE_SERVER_CLIENT_ID; the Android client is only
# the token's azp). Empty turns "Continue with Google" off.
GOOGLE_CLIENT_IDS = env.list("GOOGLE_CLIENT_IDS", default=[])

# Links in emails point here (verify-email, reset-password pages).
PUBLIC_BASE_URL = env.str("PUBLIC_BASE_URL", default="http://localhost:8000")
# Platforms send the creator back here; each accepts only the exact URI
# registered with it, so it never comes from the request host.
OAUTH_REDIRECT_BASE_URL = env.str("OAUTH_REDIRECT_BASE_URL", default=PUBLIC_BASE_URL)
# EMAIL_BACKEND, EMAIL_HOST and the rest, from one URL (docs/BACKEND.md §8).
vars().update(env.email_url("EMAIL_URL", default="consolemail://"))
# Seconds. Registering and a password reset send while the request waits, so
# a provider that stops answering must not hold the worker (Django: no limit).
EMAIL_TIMEOUT = 10
DEFAULT_FROM_EMAIL = env.str(
    "DEFAULT_FROM_EMAIL", default="pushIt <no-reply@localhost>"
)
# Who runs pushIt: core.alerts mails them (a late post, R4), and so does Django
# for a server error. Comma-separated; empty sends alerts to the log only.
ADMINS = [
    ("pushIt operator", email.strip())
    for email in env.list("ADMIN_EMAILS", default=[])
    if email.strip()
]
SERVER_EMAIL = DEFAULT_FROM_EMAIL
EMAIL_SUBJECT_PREFIX = "[pushIt] "

# One console stream with time, level and name. The API (gunicorn) has no
# `-l info` as the Celery processes do, so pushit's INFO lines would be lost
# (docs/BACKEND.md §8). Naming `django` resets Django's own setup below it, so
# the server-error mail to ADMINS and runserver's request lines are declared
# again.
LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "filters": {
        "require_debug_false": {"()": "django.utils.log.RequireDebugFalse"},
        "mask_secret_paths": {"()": "pushit.core.secret_paths.MaskSecretPaths"},
    },
    "formatters": {
        "plain": {"format": "%(asctime)s %(levelname)s %(name)s %(message)s"},
    },
    "handlers": {
        "console": {"class": "logging.StreamHandler", "formatter": "plain"},
        "mail_admins": {
            "class": "django.utils.log.AdminEmailHandler",
            "level": "ERROR",
            "filters": ["require_debug_false"],
        },
    },
    "root": {"handlers": ["console"], "level": "WARNING"},
    "loggers": {
        "pushit": {"level": "INFO"},
        "django": {"handlers": ["mail_admins"], "level": "WARNING"},
        # Both log paths, and an email link's path holds its token.
        "django.request": {"filters": ["mask_secret_paths"]},
        "django.server": {
            "handlers": ["console"],
            "level": "INFO",
            "propagate": False,
            "filters": ["mask_secret_paths"],
        },
    },
}

# Fernet keys for EncryptedTextField: the first encrypts, all decrypt.
FIELD_ENCRYPTION_KEYS = env.list("FIELD_ENCRYPTION_KEYS", default=[])

# Video storage (S3 API): any S3-compatible storage (Cloudflare R2 planned for
# production, DigitalOcean Spaces on the demo server), moto locally (compose `s3`).
S3_ENDPOINT_URL = env.str("S3_ENDPOINT_URL", default="")
S3_REGION = env.str("S3_REGION", default="auto")
S3_ACCESS_KEY_ID = env.str("S3_ACCESS_KEY_ID", default="")
S3_SECRET_ACCESS_KEY = env.str("S3_SECRET_ACCESS_KEY", default="")
S3_BUCKET = env.str("S3_BUCKET", default="pushit-videos")
# Nightly pg_dump (pushit/core/backup.py): its own private bucket, and how many
# dumps stay. Empty turns backups off; production requires it.
S3_BACKUP_BUCKET = env.str("S3_BACKUP_BUCKET", default="")
BACKUPS_KEPT = 14

# The push sender class (pushit/activity/push.py): LogSender writes pushes
# to the log; FcmSender sends them with Firebase Cloud Messaging.
PUSH_SENDER = env.str("PUSH_SENDER", default="pushit.activity.push.LogSender")
# The service-account JSON FcmSender signs in with; outside the repository.
FCM_CREDENTIALS_FILE = env.str("FCM_CREDENTIALS_FILE", default="")

# Accepts "sandbox-" purchase tokens without Google Play (docs/API.md §4.3).
# Off unless set; production refuses to start with it on.
BILLING_SANDBOX = env.bool("BILLING_SANDBOX", default=False)

# Lets the sandbox adapter stand in for a platform with no real adapter yet
# (docs/BACKEND.md §5). Off unless set; production refuses to start with it on.
PLATFORMS_SANDBOX = env.bool("PLATFORMS_SANDBOX", default=False)

# The Google OAuth client (type Web application) creators connect YouTube with
# (docs/BACKEND.md §6). With both keys YouTube is real; without, it is the
# sandbox's, where that is on.
YOUTUBE_CLIENT_ID = env.str("YOUTUBE_CLIENT_ID", default="")
YOUTUBE_CLIENT_SECRET = env.str("YOUTUBE_CLIENT_SECRET", default="")
if bool(YOUTUBE_CLIENT_ID) != bool(YOUTUBE_CLIENT_SECRET):
    raise ImproperlyConfigured(
        "YOUTUBE_CLIENT_ID and YOUTUBE_CLIENT_SECRET go together: set both or none."
    )
# Who sees what pushIt uploads. Private unless set: YouTube's own default is
# public, and a test upload must never be.
YOUTUBE_PRIVACY = env.str("YOUTUBE_PRIVACY", default="private")
if YOUTUBE_PRIVACY not in ("private", "unlisted", "public"):
    raise ImproperlyConfigured("YOUTUBE_PRIVACY must be private, unlisted or public.")

# The Meta app creators connect Instagram with, and its login configuration
# (docs/BACKEND.md §6). With all three Instagram is real; without, it is the
# sandbox's, where that is on.
META_APP_ID = env.str("META_APP_ID", default="")
META_APP_SECRET = env.str("META_APP_SECRET", default="")
META_LOGIN_CONFIG_ID = env.str("META_LOGIN_CONFIG_ID", default="")
if len({bool(META_APP_ID), bool(META_APP_SECRET), bool(META_LOGIN_CONFIG_ID)}) > 1:
    raise ImproperlyConfigured(
        "META_APP_ID, META_APP_SECRET and META_LOGIN_CONFIG_ID go together: "
        "set all or none."
    )

# Bluesky is real once turned on: it needs no keys of pushIt's, as each
# creator signs in with an app password (docs/BACKEND.md §5). Off, it is the
# sandbox's, where that is on.
BLUESKY_ENABLED = env.bool("BLUESKY_ENABLED", default=False)

# The TikTok developer app creators connect TikTok with (docs/BACKEND.md §6),
# and the https page TikTok sends them back to, which forwards to this
# server: TikTok never sends back to localhost. With all three TikTok is
# real; without, it is the sandbox's, where that is on.
TIKTOK_CLIENT_KEY = env.str("TIKTOK_CLIENT_KEY", default="")
TIKTOK_CLIENT_SECRET = env.str("TIKTOK_CLIENT_SECRET", default="")
TIKTOK_REDIRECT_URI = env.str("TIKTOK_REDIRECT_URI", default="")
if (
    len(
        {bool(TIKTOK_CLIENT_KEY), bool(TIKTOK_CLIENT_SECRET), bool(TIKTOK_REDIRECT_URI)}
    )
    > 1
):
    raise ImproperlyConfigured(
        "TIKTOK_CLIENT_KEY, TIKTOK_CLIENT_SECRET and TIKTOK_REDIRECT_URI go "
        "together: set all or none."
    )
# Until TikTok audits pushIt, a post can only be seen by its creator: the
# composer then offers "Only me" alone. True once TikTok has approved it.
TIKTOK_AUDITED = env.bool("TIKTOK_AUDITED", default=False)

# Caption variants by a language model (docs/BACKEND.md §5, Caption
# suggestions): any service with OpenAI's chat completions, such as Groq,
# OpenRouter, Gemini, Mistral or Ollama. Without a URL and a model, the
# templates answer. The key is left empty for a service that needs none.
CAPTIONS_AI_URL = env.str("CAPTIONS_AI_URL", default="")
CAPTIONS_AI_MODEL = env.str("CAPTIONS_AI_MODEL", default="")
CAPTIONS_AI_KEY = env.str("CAPTIONS_AI_KEY", default="")
# Suggestions the model writes per creator and day; the templates after.
CAPTIONS_AI_DAILY = env.int("CAPTIONS_AI_DAILY", default=30)
if bool(CAPTIONS_AI_URL) != bool(CAPTIONS_AI_MODEL):
    raise ImproperlyConfigured(
        "CAPTIONS_AI_URL and CAPTIONS_AI_MODEL go together: set both or none."
    )

CELERY_BROKER_URL = env.str("REDIS_URL", default="redis://localhost:6379/0")

_CACHE_URL = env.str("CACHE_URL", default="redis://localhost:6379/1")

# Shared by every worker: rate limits and email cooldowns are counted here.
CACHES = {
    "default": {
        "BACKEND": "django.core.cache.backends.redis.RedisCache",
        "LOCATION": _CACHE_URL,
    }
}

# The sandbox platforms' posts (platforms/sandbox.py): the cache's Redis
# database unless set, apart from the broker's queues.
SANDBOX_REDIS_URL = env.str("SANDBOX_REDIS_URL", default=_CACHE_URL)
CELERY_TIMEZONE = "UTC"
CELERY_TASK_ACKS_LATE = True
CELERY_WORKER_PREFETCH_MULTIPLIER = 1
CELERY_BEAT_SCHEDULE = {
    "publishing-tick": {
        "task": "pushit.publishing.tasks.tick",
        "schedule": dt.timedelta(minutes=1),
    },
    "publishing-refresh-stats": {
        "task": "pushit.publishing.tasks.refresh_all_stats",
        "schedule": dt.timedelta(hours=1),
    },
    "publishing-forget-deletions": {
        "task": "pushit.publishing.tasks.forget_finished_deletions",
        "schedule": dt.timedelta(days=1),
    },
    "publishing-alert-late": {
        "task": "pushit.publishing.tasks.alert_late_targets",
        "schedule": dt.timedelta(minutes=1),
    },
    "core-back-up-database": {
        "task": "pushit.core.tasks.back_up_database",
        "schedule": crontab(hour=3, minute=0),
    },
    "activity-forget-old": {
        "task": "pushit.activity.tasks.forget_old_activity",
        "schedule": dt.timedelta(days=1),
    },
    # Renews sign-ins before they expire; reminds when one cannot be renewed.
    "accounts-keep-sign-ins-fresh": {
        "task": "pushit.accounts.tasks.keep_sign_ins_fresh",
        "schedule": dt.timedelta(hours=1),
    },
    "media-forget-unfinished-uploads": {
        "task": "pushit.media.tasks.forget_unfinished_uploads",
        "schedule": dt.timedelta(hours=1),
    },
    "posts-delete-unused-videos": {
        "task": "pushit.posts.tasks.delete_unused_videos",
        "schedule": dt.timedelta(days=1),
    },
}
