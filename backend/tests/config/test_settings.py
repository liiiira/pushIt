import logging
import os
import re
import subprocess
import sys
from typing import Any

import pytest

from config.settings import base
from tests.production import (
    demo_settings,
    production_settings,
    start_demo,
    start_production,
)

_LOG_FROM_A_DJANGO_PROCESS = """
import logging
import django

django.setup()
logging.getLogger("pushit.accounts.services").info("refused the code")
logging.getLogger("django.request").info("routine request")
logging.getLogger("django.request").warning("bad request")
logging.getLogger("django.server").info('"GET /api/v1/health HTTP/1.1" 200 15')
"""


def test_every_worker_shares_one_cache() -> None:
    """Rate limits are counted in the cache, so it must not live in one process."""
    assert (
        base.CACHES["default"]["BACKEND"]
        == "django.core.cache.backends.redis.RedisCache"
    )


def test_the_sandbox_keeps_its_posts_in_the_cache_s_redis_by_default() -> None:
    assert base.CACHES["default"]["LOCATION"] == base.SANDBOX_REDIS_URL


def test_a_django_process_logs_pushit_info_with_time_level_and_name() -> None:
    """The API process (gunicorn) has no `-l info` as the Celery ones do
    (docs/BACKEND.md §8: alerts go to the API's and the worker's logs)."""
    result = subprocess.run(  # noqa: S603 (fixed arguments, no shell)
        [sys.executable, "-c", _LOG_FROM_A_DJANGO_PROCESS],
        env=os.environ | {"DJANGO_SETTINGS_MODULE": "config.settings.test"},
        capture_output=True,
        text=True,
        check=True,
    )

    lines = result.stderr.splitlines()
    stamp = r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}"
    assert any(
        re.fullmatch(
            rf"{stamp},\d+ INFO pushit\.accounts\.services refused the code", line
        )
        for line in lines
    ), lines
    assert any(line.endswith("WARNING django.request bad request") for line in lines)
    assert not any("routine request" in line for line in lines)
    # runserver's request lines, which the emulator runs read.
    assert any(
        line.endswith('INFO django.server "GET /api/v1/health HTTP/1.1" 200 15')
        for line in lines
    )


def test_a_server_error_still_mails_the_operators(settings: Any, mailoutbox) -> None:
    settings.ADMINS = [("pushIt operator", "ops@example.com")]

    logging.getLogger("django.request").error("Internal Server Error: /api/v1/x")

    assert [message.to for message in mailoutbox] == [["ops@example.com"]]


def test_production_starts_with_every_secret_set() -> None:
    result = start_production()

    assert result.returncode == 0, result.stderr


@pytest.mark.parametrize(
    "name",
    [
        "DJANGO_SECRET_KEY",
        "FIELD_ENCRYPTION_KEYS",
        "DJANGO_ALLOWED_HOSTS",
        "S3_ENDPOINT_URL",
        "S3_ACCESS_KEY_ID",
        "S3_SECRET_ACCESS_KEY",
    ],
)
def test_production_refuses_to_start_without(name: str) -> None:
    result = start_production(**{name: ""})

    assert result.returncode != 0
    assert f"{name} is required in production" in result.stderr


def test_production_refuses_fcm_without_its_service_account_file() -> None:
    result = start_production(
        PUSH_SENDER="pushit.activity.push.FcmSender", FCM_CREDENTIALS_FILE=""
    )

    assert result.returncode != 0
    assert "FCM_CREDENTIALS_FILE is required" in result.stderr


def test_production_starts_with_fcm_and_its_file() -> None:
    result = start_production(
        PUSH_SENDER="pushit.activity.push.FcmSender",
        FCM_CREDENTIALS_FILE="/run/secrets/firebase-service-account.json",
    )

    assert result.returncode == 0, result.stderr


def test_tests_never_send_real_pushes_whatever_the_env_says() -> None:
    """A developer's .env may switch FCM on for the dev server; the tests
    read the same file and must still never reach a phone."""
    env = os.environ | {
        "PUSH_SENDER": "pushit.activity.push.FcmSender",
        "FCM_CREDENTIALS_FILE": "/home/someone/firebase-service-account.json",
    }
    code = (
        "import config.settings.test as s; "
        "print(s.PUSH_SENDER, repr(s.FCM_CREDENTIALS_FILE))"
    )

    result = subprocess.run(  # noqa: S603 (fixed arguments, no shell)
        [sys.executable, "-c", code],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )

    assert result.stdout.split() == ["pushit.activity.push.LogSender", "''"], (
        result.stderr
    )


_YOUTUBE = {
    "YOUTUBE_CLIENT_ID": "id.apps.googleusercontent.com",
    "YOUTUBE_CLIENT_SECRET": "secret",
}


def test_tests_never_reach_youtube_whatever_the_env_says() -> None:
    """A developer's .env holds real keys for the dev server."""
    result = subprocess.run(
        [
            sys.executable,
            "-c",
            "import config.settings.test as s; "
            "print(repr(s.YOUTUBE_CLIENT_ID), repr(s.YOUTUBE_CLIENT_SECRET))",
        ],
        env=os.environ | _YOUTUBE,
        capture_output=True,
        text=True,
        check=False,
    )

    assert result.stdout.split() == ["''", "''"], result.stderr


def test_youtube_uploads_are_private_unless_set() -> None:
    """YouTube's own default is public: a test must never go public."""
    assert production_settings("YOUTUBE_PRIVACY", YOUTUBE_PRIVACY=None) == {
        "YOUTUBE_PRIVACY": "private"
    }


@pytest.mark.parametrize("missing", list(_YOUTUBE))
def test_one_youtube_key_without_the_other_is_refused(missing: str) -> None:
    result = start_production(**(_YOUTUBE | {missing: ""}))

    assert result.returncode != 0
    assert "YOUTUBE_CLIENT_ID and YOUTUBE_CLIENT_SECRET go together" in result.stderr


def test_an_unknown_youtube_privacy_is_refused() -> None:
    result = start_production(**_YOUTUBE, YOUTUBE_PRIVACY="hidden")

    assert result.returncode != 0
    assert "YOUTUBE_PRIVACY must be private, unlisted or public" in result.stderr


def test_the_demo_server_is_production_with_the_sandboxes_on() -> None:
    """The hand-in server: no real platform adapter or Google Play billing
    exists yet, so graders connect and pay in the sandboxes."""
    assert demo_settings(
        "DEBUG",
        "SESSION_COOKIE_SECURE",
        "PLATFORMS_SANDBOX",
        "BILLING_SANDBOX",
        PLATFORMS_SANDBOX="true",
    ) == {
        "DEBUG": False,
        "SESSION_COOKIE_SECURE": True,
        "PLATFORMS_SANDBOX": True,
        "BILLING_SANDBOX": True,
    }


def test_the_demo_server_still_needs_every_secret() -> None:
    result = start_demo(DJANGO_SECRET_KEY="")

    assert result.returncode != 0
    assert "DJANGO_SECRET_KEY is required in production" in result.stderr


def test_production_still_refuses_the_sandboxes() -> None:
    result = start_production(PLATFORMS_SANDBOX="true")

    assert result.returncode != 0
    assert "PLATFORMS_SANDBOX must be off in production" in result.stderr


def test_the_email_settings_leave_no_stray_setting_behind() -> None:
    assert not hasattr(base, "EMAIL_CONFIG")
    assert base.EMAIL_BACKEND


def test_an_email_provider_never_holds_a_worker_for_long() -> None:
    """Emails go out while the request waits (registering, a reset)."""
    assert 0 < base.EMAIL_TIMEOUT <= 30


_EMAIL = (
    "EMAIL_BACKEND",
    "EMAIL_HOST",
    "EMAIL_PORT",
    "EMAIL_USE_TLS",
    "EMAIL_USE_SSL",
    "EMAIL_HOST_USER",
    "EMAIL_HOST_PASSWORD",
)
_SMTP = "django.core.mail.backends.smtp.EmailBackend"


@pytest.mark.parametrize(
    ("url", "port", "tls", "ssl"),
    [
        # STARTTLS on 587, as most providers document it.
        ("smtp+tls://apikey:p%40ss%2Fword@smtp.example.com:587", 587, True, None),
        # TLS from the first byte on 465.
        ("smtp+ssl://apikey:p%40ss%2Fword@smtp.example.com:465", 465, None, True),
    ],
)
def test_production_sends_through_the_provider_in_email_url(
    url: str, port: int, tls: bool | None, ssl: bool | None
) -> None:
    found = production_settings(
        *_EMAIL, EMAIL_URL=url, DEFAULT_FROM_EMAIL="pushIt <hello@pushit.example>"
    )

    assert found == {
        "EMAIL_BACKEND": _SMTP,
        "EMAIL_HOST": "smtp.example.com",
        "EMAIL_PORT": port,
        "EMAIL_USE_TLS": tls,
        "EMAIL_USE_SSL": ssl,
        "EMAIL_HOST_USER": "apikey",
        # Percent-encoded in the URL.
        "EMAIL_HOST_PASSWORD": "p@ss/word",
    }


def test_production_needs_a_sender_once_it_sends_email() -> None:
    result = start_production(
        EMAIL_URL="smtp+tls://apikey:secret@smtp.example.com:587",
        DEFAULT_FROM_EMAIL="",
    )

    assert result.returncode != 0
    assert "DEFAULT_FROM_EMAIL is required in production" in result.stderr


def test_production_without_email_needs_no_sender() -> None:
    """Until EMAIL_URL is set, emails go to the log (docs/BACKEND.md §8)."""
    result = start_production(EMAIL_URL=None, DEFAULT_FROM_EMAIL="")

    assert result.returncode == 0, result.stderr


_META = {
    "META_APP_ID": "1",
    "META_APP_SECRET": "secret",
    "META_LOGIN_CONFIG_ID": "2",
}


def test_tests_never_reach_instagram_whatever_the_env_says() -> None:
    names = ", ".join(f"repr(s.{name})" for name in _META)
    result = subprocess.run(  # noqa: S603 (fixed arguments, no shell)
        [sys.executable, "-c", f"import config.settings.test as s; print({names})"],
        env=os.environ | _META,
        capture_output=True,
        text=True,
        check=False,
    )

    assert result.stdout.split() == ["''", "''", "''"], result.stderr


@pytest.mark.parametrize("missing", list(_META))
def test_one_meta_key_without_the_others_is_refused(missing: str) -> None:
    result = start_production(**(_META | {missing: ""}))

    assert result.returncode != 0
    assert "META_APP_SECRET and META_LOGIN_CONFIG_ID go together" in result.stderr
