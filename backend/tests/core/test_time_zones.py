from zoneinfo import ZoneInfo

import pytest

from pushit.core.time_zones import zone_or_none


def test_an_iana_name_gives_its_zone() -> None:
    assert zone_or_none("Africa/Algiers") == ZoneInfo("Africa/Algiers")


@pytest.mark.parametrize("name", ["Mars/Olympus", "", "../../etc/passwd"])
def test_anything_else_gives_none(name: str) -> None:
    assert zone_or_none(name) is None
