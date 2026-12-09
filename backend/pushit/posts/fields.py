"""JSON columns whose Python value is typed (posts.content).

Every assignment converts: loading a row, creating a post, setting the
attribute, so code never sees the JSON. Saving, validating (the admin) and
dumping convert back. Conversions take a value of either kind, as
refresh_from_db sets typed values and lookups pass JSON.

Migrations see a plain JSONField: the column is the same.
"""

from typing import Any

from django.db import models
from django.db.models.query_utils import DeferredAttribute

from pushit.posts.content import Copy, TikTokSettings


class _Converting(DeferredAttribute):
    def __set__(self, instance: models.Model, value: Any) -> None:
        instance.__dict__[self.field.attname] = self.field.typed(value)


class _TypedJSONField(models.JSONField):
    descriptor_class = _Converting

    def typed(self, value: Any) -> Any:
        raise NotImplementedError

    def json(self, value: Any) -> Any:
        raise NotImplementedError

    def get_prep_value(self, value: Any) -> Any:
        return super().get_prep_value(self.json(value))

    def validate(self, value: Any, model_instance: models.Model | None) -> None:
        super().validate(self.json(value), model_instance)

    def value_from_object(self, obj: models.Model) -> Any:
        return self.json(super().value_from_object(obj))

    def deconstruct(self) -> tuple[str, str, list[Any], dict[str, Any]]:
        name, _, args, kwargs = super().deconstruct()
        return name, "django.db.models.JSONField", args, kwargs


class CopiesField(_TypedJSONField):
    """list[Copy]."""

    def typed(self, value: Any) -> Any:
        if value is None:
            return None
        return [c if isinstance(c, Copy) else Copy.from_json(c) for c in value]

    def json(self, value: Any) -> Any:
        if value is None or not isinstance(value, list):
            return value
        return [c.to_json() if isinstance(c, Copy) else c for c in value]


class TikTokSettingsField(_TypedJSONField):
    """TikTokSettings, or None when TikTok is not a target."""

    def typed(self, value: Any) -> Any:
        if value is None or isinstance(value, TikTokSettings):
            return value
        return TikTokSettings.from_json(value)

    def json(self, value: Any) -> Any:
        return value.to_json() if isinstance(value, TikTokSettings) else value
