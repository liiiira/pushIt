"""Activity's answers to users' signals: users cannot import activity."""

from typing import Any

from django.dispatch import receiver

from pushit.activity import services
from pushit.users.signals import signed_out


@receiver(signed_out, dispatch_uid="activity-forget-device")
def _forget_device(user: Any, fcm_token: str = "", **_: Any) -> None:
    if fcm_token:
        services.forget_device(user, fcm_token)
