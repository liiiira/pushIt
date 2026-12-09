import logging
import os
import re
import subprocess
import sys
from typing import Any

from config.settings import base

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
