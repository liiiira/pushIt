from pushit.core.choices import AccountMode, Platform, in_platform_order
from tests.dart_enums import dart_enum_names


def test_platforms_match_the_app_enum_in_order() -> None:
    assert Platform.values == dart_enum_names("platform_id.dart")


def test_account_modes_match_the_app_enum() -> None:
    assert AccountMode.values == dart_enum_names("account_mode.dart")


def test_platform_labels_are_the_brand_names() -> None:
    """Shown in account labels and on the consent page."""
    assert [p.label for p in Platform] == [
        "YouTube",
        "Instagram",
        "TikTok",
        "Facebook",
        "Threads",
        "LinkedIn",
        "Bluesky",
        "X",
    ]


def test_in_platform_order_sorts_as_the_app_lists_platforms() -> None:
    assert in_platform_order([Platform.X, "youtube", Platform.TIKTOK]) == [
        "youtube",
        Platform.TIKTOK,
        Platform.X,
    ]


def test_in_platform_order_reads_each_platform_through_a_key() -> None:
    rows = [{"platform": "x"}, {"platform": "instagram"}]

    assert in_platform_order(rows, key=lambda row: row["platform"]) == [
        {"platform": "instagram"},
        {"platform": "x"},
    ]
