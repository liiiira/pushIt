"""Paths that carry a secret: the email links, whose uid and token are in the
path (docs/BACKEND.md §8). Logs show their route only. Plain Python, so
gunicorn's settings can use it before Django starts."""

import logging
import re

_EMAIL_LINK = re.compile(r"/(verify-email|reset-password)/[^/\s]+/[^/\s]+/?")


def masked(text: str) -> str:
    """`text` with each email link's uid and token replaced by `…`."""
    return _EMAIL_LINK.sub(lambda match: f"/{match.group(1)}/…/", text)


class MaskSecretPaths(logging.Filter):
    """For `django.request`, which logs a 4xx or 5xx with its path."""

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.msg, str):
            record.msg = masked(record.msg)
        if isinstance(record.args, tuple):
            record.args = tuple(
                masked(arg) if isinstance(arg, str) else arg for arg in record.args
            )
        return True
