from django.db.models.signals import pre_delete
from django.dispatch import receiver

from pushit.accounts.connect import revoke_later
from pushit.accounts.models import ConnectedAccount


@receiver(pre_delete, sender=ConnectedAccount)
def revoke_tokens_of_deleted_account(
    sender: type, instance: ConnectedAccount, **kwargs: object
) -> None:
    """Disconnecting and deleting the user both end here (spec R12)."""
    revoke_later(instance.platform, instance.access_token, instance.refresh_token)
