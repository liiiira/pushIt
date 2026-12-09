"""Activity tasks: old items forgotten, and pushes sent after the commit."""

from celery import shared_task

from pushit.activity import push, services


@shared_task
def forget_old_activity() -> int:
    """Daily: the activity screen shows 30 days (docs/API.md §4.4)."""
    return services.forget_old_activity()


@shared_task
def send_push(tokens: list[str], data: dict[str, str]) -> None:
    """One message to each of a creator's devices."""
    sender = push.sender()
    for token in tokens:
        sender.send(token, data)
