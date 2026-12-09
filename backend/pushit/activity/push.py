"""Sending pushes to a creator's devices (docs/API.md §4.4, Push).

settings.PUSH_SENDER names the sender class. LogSender writes each push to
the log until Firebase Cloud Messaging is set up (Phase 3).
"""

import logging
from typing import Protocol

from celery import shared_task
from django.conf import settings
from django.utils.module_loading import import_string

logger = logging.getLogger(__name__)


class PushSender(Protocol):
    def send(self, token: str, data: dict[str, str]) -> None:
        """Sends a data-only, high-priority message to the device."""


class LogSender:
    """Development: logs the push. The token stays out of the log."""

    def send(self, token: str, data: dict[str, str]) -> None:
        logger.info("push %s to device …%s: %s", data.get("kind"), token[-6:], data)


def sender() -> PushSender:
    return import_string(settings.PUSH_SENDER)()


@shared_task
def send_push(tokens: list[str], data: dict[str, str]) -> None:
    """One message to each of a creator's devices. Its own module, not tasks:
    services queues it, and tasks imports services."""
    one = sender()
    for token in tokens:
        one.send(token, data)
