"""Serializer pieces shared across apps."""

from typing import Any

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
