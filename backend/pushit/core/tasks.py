"""Core's scheduled task: the nightly database backup."""

import logging

from celery import shared_task
from django.conf import settings

from pushit.core import backup

logger = logging.getLogger(__name__)


@shared_task
def back_up_database() -> str | None:
    """Nightly (beat): the database to the backup bucket, unless none is set."""
    if not settings.S3_BACKUP_BUCKET:
        logger.info("No backup: S3_BACKUP_BUCKET is empty.")
        return None
    return backup.back_up_database()
