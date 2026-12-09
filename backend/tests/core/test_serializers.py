import pytest
from rest_framework import serializers
from rest_framework.exceptions import ValidationError

from pushit.core.choices import AccountMode, Platform
from pushit.core.serializers import EnumField, NullWhenBlank, validated


class _Target(NullWhenBlank, serializers.Serializer):
    null_when_blank = ("url",)

    url = serializers.CharField(allow_blank=True)
    caption = serializers.CharField(allow_blank=True)


def test_a_listed_field_stored_blank_is_null() -> None:
    assert _Target({"url": "", "caption": ""}).data == {"url": None, "caption": ""}


def test_a_listed_field_with_a_value_keeps_it() -> None:
    target = {"url": "https://youtu.be/v1", "caption": "Hi"}

    assert _Target(target).data == target


class _Connect(serializers.Serializer):
    mode = EnumField(AccountMode)
    platforms = serializers.ListField(child=EnumField(Platform))


def test_an_enum_field_gives_the_member_not_its_string() -> None:
    shape = _Connect(data={"mode": "assisted", "platforms": ["x", "youtube"]})

    assert shape.is_valid()
    mode, platforms = shape.validated_data["mode"], shape.validated_data["platforms"]
    assert (type(mode), mode) == (AccountMode, AccountMode.ASSISTED)
    assert [type(p) for p in platforms] == [Platform, Platform]
    assert platforms == [Platform.X, Platform.YOUTUBE]


def test_an_enum_field_refuses_another_value() -> None:
    shape = _Connect(data={"mode": "manual", "platforms": ["myspace"]})

    assert not shape.is_valid()
    assert shape.errors["mode"][0].code == "invalid_choice"
    assert shape.errors["platforms"][0][0].code == "invalid_choice"


def test_an_enum_field_answers_with_the_value() -> None:
    assert _Connect({"mode": AccountMode.ASSISTED, "platforms": [Platform.X]}).data == {
        "mode": "assisted",
        "platforms": ["x"],
    }


class _Count(serializers.Serializer):
    count = serializers.IntegerField(min_value=0)


def test_validated_answers_the_valid_data() -> None:
    assert validated(_Count, {"count": "3"}) == {"count": 3}


def test_validated_refuses_invalid_data_as_the_api_does() -> None:
    with pytest.raises(ValidationError) as refused:
        validated(_Count, {"count": -1})

    assert set(refused.value.detail) == {"count"}
