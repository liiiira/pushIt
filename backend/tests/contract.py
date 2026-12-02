"""Reads the shared contract files in docs/api (docs/API.md §5)."""

import json
from pathlib import Path
from typing import Any

DOCS_API = Path(__file__).resolve().parents[2] / "docs" / "api"


def case_file(name: str) -> Any:
    return json.loads((DOCS_API / "cases" / name).read_text())
