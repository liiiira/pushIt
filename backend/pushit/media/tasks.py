"""Media tasks: unfinished uploads forgotten, and stored files deleted,
tried again while storage fails."""

from botocore.exceptions import BotoCoreError, ClientError
from celery import shared_task

from pushit.media import services, storage


@shared_task
def forget_unfinished_uploads() -> int:
    """Hourly (CELERY_BEAT_SCHEDULE): uploads left unfinished for 24 hours."""
    return services.forget_unfinished_uploads()


@shared_task(
    autoretry_for=(BotoCoreError, ClientError), retry_backoff=True, max_retries=8
)
def delete_stored(key: str, multipart_id: str = "") -> None:
    storage.delete(key, multipart_id)
