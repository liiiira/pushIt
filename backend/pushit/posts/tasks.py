"""Posts' scheduled task: videos no post or draft uses are deleted."""

from celery import shared_task

from pushit.posts import services


@shared_task
def delete_unused_videos() -> int:
    """Daily (CELERY_BEAT_SCHEDULE)."""
    return services.delete_unused_videos()
