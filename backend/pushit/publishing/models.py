from typing import ClassVar

from django.conf import settings
from django.db import models

from pushit.core.choices import Platform
from pushit.core.models import BaseModel
from pushit.platforms.choices import DeleteMethod
from pushit.publishing.choices import DeletionOutcome


class DeletionJob(BaseModel):
    """Delete everywhere (spec F8). Holds the post's id, not a foreign key:
    it outlives the post by a day, so the app's last poll sees every step
    removed."""

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="deletions"
    )
    post_id = models.UUIDField(unique=True)
    finished_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f"Deletion of post {self.post_id}"


class DeletionStep(BaseModel):
    """One platform the post was on when the deletion started."""

    job = models.ForeignKey(DeletionJob, on_delete=models.CASCADE, related_name="steps")
    platform = models.CharField(max_length=16, choices=Platform.choices)
    method = models.CharField(max_length=16, choices=DeleteMethod.choices)
    outcome = models.CharField(max_length=16, choices=DeletionOutcome.choices)
    # Delete calls made; network errors are tried again up to a limit.
    attempts = models.PositiveSmallIntegerField(default=0)

    class Meta:
        constraints: ClassVar[list] = [
            models.UniqueConstraint(
                fields=("job", "platform"), name="publishing_one_step_per_platform"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.get_platform_display()}: {self.get_outcome_display()}"
