"""Accounts' scheduled task: sign-ins renewed before they end."""

from celery import shared_task

from pushit.accounts.renewal import remind_to_reconnect, renew_due_sign_ins


@shared_task
def keep_sign_ins_fresh() -> None:
    """Hourly (CELERY_BEAT_SCHEDULE): renews what can be, then reminds the
    creators about the sign-ins that could not be."""
    renew_due_sign_ins()
    remind_to_reconnect()
