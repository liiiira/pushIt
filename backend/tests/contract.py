"""Reads the shared contract files in docs/api (docs/API.md §5)."""

import json
from dataclasses import dataclass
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


@dataclass(frozen=True)
class _OrNull:
    """A field that some example items leave null."""

    shape: Any


def _merged(items: list) -> Any:
    """Example items as one: each field takes its first value that is not
    null, so a null in one item does not let any type through."""
    present = [item for item in items if item is not None]
    if not present:
        return None
    if len(present) < len(items):
        return _OrNull(_merged(present))
    if all(isinstance(item, dict) for item in present):
        keys = dict.fromkeys(key for item in present for key in item)
        return {key: _merged([item.get(key) for item in present]) for key in keys}
    if all(isinstance(item, list) for item in present):
        return [value for item in present for value in item]
    return present[0]


def _assert_same_shape(actual: Any, expected: Any, path: str) -> None:
    if isinstance(expected, _OrNull):
        if actual is None:
            return
        expected = expected.shape
    if isinstance(expected, dict):
        assert isinstance(actual, dict), f"{path}: expected an object"
        assert sorted(actual) == sorted(expected), f"{path}: keys differ"
        for key, value in expected.items():
            _assert_same_shape(actual[key], value, f"{path}.{key}")
    elif isinstance(expected, list):
        assert isinstance(actual, list), f"{path}: expected a list"
        # Examples show items that differ (stats or null): each item is held
        # to all of them merged.
        like = _merged(expected)
        for index, item in enumerate(actual):
            _assert_same_shape(item, like, f"{path}[{index}]")
    elif expected is not None and actual is not None:
        assert type(actual) is type(expected), f"{path}: {type(actual).__name__}"
