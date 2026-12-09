from typing import Any

from django.db.models.signals import pre_delete
from django.dispatch import receiver

from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import revoke_later


@receiver(pre_delete, sender=ConnectedAccount, dispatch_uid="accounts-revoke-on-delete")
def _revoke_tokens_of_deleted_account(instance: ConnectedAccount, **_: Any) -> None:
    """Disconnecting and deleting the user both end here (spec R12)."""
    revoke_later(instance.platform, instance.access_token, instance.refresh_token)
