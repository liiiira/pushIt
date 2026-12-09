import uuid
from collections.abc import Iterable
from typing import Any

from django.db import models


class BaseModel(models.Model):
    """UUID primary key (API ids are UUID strings) and timestamps."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        abstract = True

    def save(
        self, *args: Any, update_fields: Iterable[str] | None = None, **kwargs: Any
    ) -> None:
        """auto_now sets updated_at only when it is saved, so a partial save
        saves it too. An empty update_fields still saves nothing."""
        if update_fields is not None:
            update_fields = list(update_fields)
            if update_fields and "updated_at" not in update_fields:
                update_fields.append("updated_at")
        super().save(*args, update_fields=update_fields, **kwargs)
