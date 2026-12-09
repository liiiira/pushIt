"""Posts' answer to a deleted account: its posts are marked changed, so
the app fetches them again."""

from typing import Any

from django.db.models.signals import pre_delete
from django.dispatch import receiver
from django.utils import timezone

from pushit.accounts.models import ConnectedAccount
from pushit.posts.models import Post


@receiver(pre_delete, sender=ConnectedAccount, dispatch_uid="posts-account-deleted")
def _mark_the_posts_of_a_deleted_account_as_changed(
    instance: ConnectedAccount, **_: Any
) -> None:
    """Their targets lose account_id: the app must hear of it (GET posts)."""
    Post.objects.filter(targets__account=instance).update(updated_at=timezone.now())
