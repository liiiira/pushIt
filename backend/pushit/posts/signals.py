from django.db.models.signals import pre_delete
from django.dispatch import receiver
from django.utils import timezone

from pushit.accounts.models import ConnectedAccount
from pushit.posts.models import Post


@receiver(pre_delete, sender=ConnectedAccount)
def mark_the_posts_of_a_deleted_account_as_changed(
    sender: type, instance: ConnectedAccount, **kwargs: object
) -> None:
    """Their targets lose account_id: the app must hear of it (GET posts)."""
    Post.objects.filter(targets__account=instance).update(updated_at=timezone.now())
