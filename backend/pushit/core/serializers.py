"""Serializer pieces shared across apps."""

from typing import Any

from django.db import models
from rest_framework import serializers


class NullWhenBlank(serializers.Serializer):
    """The fields in null_when_blank are null when stored blank: the model
    keeps "", the app's field is null."""

    null_when_blank: tuple[str, ...] = ()

    def to_representation(self, instance: Any) -> dict[str, Any]:
        data = super().to_representation(instance)
        for key in self.null_when_blank:
            data[key] = data[key] or None
        return data


class EnumField(serializers.ChoiceField):
    """A choice whose validated value is the enum's member, not its string, so
    services always get the enum (docs/CONVENTIONS.md §11)."""

    def __init__(self, enum: type[models.TextChoices], **kwargs: Any) -> None:
        self.enum = enum
        super().__init__(choices=enum.choices, **kwargs)

    def to_internal_value(self, data: Any) -> models.TextChoices:
        return self.enum(super().to_internal_value(data))


def validated(serializer: type[serializers.Serializer], data: Any) -> dict[str, Any]:
    """The data a view received, validated; invalid data is the API's 400."""
    checked = serializer(data=data)
    checked.is_valid(raise_exception=True)
    return checked.validated_data
