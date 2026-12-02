"""Reads enum names from the app's Dart sources, so server choices cannot drift."""

import re
from pathlib import Path

DART_ENUMS = Path(__file__).resolve().parents[2] / "lib" / "domain" / "enums"


def dart_enum_names(file_name: str) -> list[str]:
    """The value names of the one enum in lib/domain/enums/<file_name>, in order."""
    source = (DART_ENUMS / file_name).read_text()
    body = re.search(r"enum\s+\w+\s*\{([^}]*)\}", source)
    assert body, f"No enum in {file_name}"
    without_comments = re.sub(r"//[^\n]*", "", body.group(1))
    return [name.strip() for name in without_comments.split(",") if name.strip()]
