"""Reads the shared contract files in docs/api (docs/API.md §5)."""

import json
from pathlib import Path
from typing import Any

DOCS_API = Path(__file__).resolve().parents[2] / "docs" / "api"


def case_file(name: str) -> Any:
    return json.loads((DOCS_API / "cases" / name).read_text())


def example(name: str) -> Any:
    return json.loads((DOCS_API / "examples" / name).read_text())


def assert_shape(actual: Any, example_name: str) -> None:
    """The response has the example's keys, nested, with the same JSON types."""
    _assert_same_shape(actual, example(example_name), path=example_name)


def _assert_same_shape(actual: Any, expected: Any, path: str) -> None:
    if isinstance(expected, dict):
        assert isinstance(actual, dict), f"{path}: expected an object"
        assert sorted(actual) == sorted(expected), f"{path}: keys differ"
        for key, value in expected.items():
            _assert_same_shape(actual[key], value, f"{path}.{key}")
    elif isinstance(expected, list):
        assert isinstance(actual, list), f"{path}: expected a list"
        for index, item in enumerate(actual):
            _assert_same_shape(item, expected[0], f"{path}[{index}]")
    elif expected is not None and actual is not None:
        assert type(actual) is type(expected), f"{path}: {type(actual).__name__}"
