from rest_framework import serializers

from pushit.core.serializers import NullWhenBlank


class _Target(NullWhenBlank, serializers.Serializer):
    null_when_blank = ("url",)

    url = serializers.CharField(allow_blank=True)
    caption = serializers.CharField(allow_blank=True)


def test_a_listed_field_stored_blank_is_null() -> None:
    assert _Target({"url": "", "caption": ""}).data == {"url": None, "caption": ""}


def test_a_listed_field_with_a_value_keeps_it() -> None:
    target = {"url": "https://youtu.be/v1", "caption": "Hi"}

    assert _Target(target).data == target
