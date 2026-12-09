"""Activity's scheduled task: old items forgotten. Pushes are sent by
push.send_push, which services queues."""

from celery import shared_task

from pushit.activity import services


@shared_task
def forget_old_activity() -> int:
    """Daily: the activity screen shows 30 days (docs/API.md §4.4)."""
    return services.forget_old_activity()
