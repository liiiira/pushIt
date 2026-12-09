import re

import pytest

from pushit.core.choices import Platform
from pushit.core.converters import PlatformConverter


@pytest.mark.parametrize("platform", list(Platform))
def test_each_platform_matches_and_becomes_its_member(platform: Platform) -> None:
    converter = PlatformConverter()

    assert re.fullmatch(converter.regex, platform.value)
    member = converter.to_python(platform.value)
    assert (type(member), member) == (Platform, platform)
    assert converter.to_url(member) == platform.value


@pytest.mark.parametrize("value", ["myspace", "YouTube", "youtube2", "x/y", ""])
def test_anything_else_does_not_match(value: str) -> None:
    assert not re.fullmatch(PlatformConverter.regex, value)
