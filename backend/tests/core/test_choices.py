from pushit.core.choices import AccountMode, Platform
from tests.dart_enums import dart_enum_names


def test_platforms_match_the_app_enum_in_order() -> None:
    assert Platform.values == dart_enum_names("platform_id.dart")


def test_account_modes_match_the_app_enum() -> None:
    assert AccountMode.values == dart_enum_names("account_mode.dart")
