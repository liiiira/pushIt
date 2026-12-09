from collections.abc import Iterator

import pytest
import time_machine
from django.core.cache import cache
from rest_framework.test import APIClient


@pytest.fixture
def api_client() -> APIClient:
    return APIClient()


@pytest.fixture(autouse=True)
def _fresh_cache() -> None:
    """Throttle counters live in the cache; each test starts from zero."""
    cache.clear()


@pytest.fixture
def frozen(request: pytest.FixtureRequest) -> Iterator[None]:
    """Time stands still at the test module's NOW. A module asks for it with
    pytest.mark.usefixtures("frozen"), so it is set before the data fixtures."""
    with time_machine.travel(request.module.NOW, tick=False):
        yield
