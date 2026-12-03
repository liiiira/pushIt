"""Deleting a row deletes its file (docs/BACKEND.md §4). Deleting the user too."""

from django.db import transaction
from django.db.models.signals import post_delete
from django.dispatch import receiver

from pushit.media.models import Upload, VideoAsset
from pushit.media.tasks import delete_stored


@receiver(post_delete, sender=VideoAsset)
def delete_the_file_of_a_video(
    sender: type, instance: VideoAsset, **kwargs: object
) -> None:
    transaction.on_commit(lambda: delete_stored.delay(instance.storage_key))


@receiver(post_delete, sender=Upload)
def delete_the_parts_of_an_unfinished_upload(
    sender: type, instance: Upload, **kwargs: object
) -> None:
    """The file of a finished upload belongs to its video."""
    if instance.video_id is None:
        key, multipart_id = instance.storage_key, instance.multipart_id
        transaction.on_commit(lambda: delete_stored.delay(key, multipart_id))
