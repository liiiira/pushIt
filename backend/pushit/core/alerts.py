"""Alerts for whoever runs pushIt: a log line at ERROR, and a mail to ADMINS.

Until an email provider is set up (Phase 3), the mail goes to the log too.
"""

import datetime as dt
import logging

from django.core.cache import cache
from django.core.mail import mail_admins
from django.utils import timezone

logger = logging.getLogger("pushit.alerts")

ONCE_PER = dt.timedelta(hours=24)


def alert_operators(subject: str, message: str, *, once_key: str) -> bool:
    """Alerts at most once per once_key per day; True when it alerted."""
    key = f"alert:{once_key}"
    now = timezone.now()
    last = cache.get(key)
    if last is not None and now - last < ONCE_PER:
        return False
    cache.set(key, now, timeout=int(2 * ONCE_PER.total_seconds()))
    logger.error("%s: %s", subject, message)
    mail_admins(subject, message, fail_silently=True)
    return True
