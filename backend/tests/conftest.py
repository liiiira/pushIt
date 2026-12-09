from collections.abc import Iterator

import pytest
import time_machine
from django.core.cache import cache
from rest_framework.test import APIClient

from pushit.platforms import sandbox
from pushit.users.models import User
from tests.clients import signed_in
from tests.users.factories import UserFactory


@pytest.fixture
def api_client() -> APIClient:
    return APIClient()


@pytest.fixture(autouse=True)
def _fresh_cache() -> None:
    """Throttle counters live in the cache; each test starts from zero."""
    cache.clear()


@pytest.fixture(autouse=True)
def _every_sandbox_token_alive() -> None:
    """The sandbox remembers revoked tokens in Redis, which outlives a test;
    tests share made-up tokens, so each one starts with them all alive."""
    sandbox._redis().delete(sandbox.DEAD_TOKENS_KEY)


@pytest.fixture
def frozen(request: pytest.FixtureRequest) -> Iterator[None]:
    """Time stands still at the test module's NOW. A module asks for it with
    pytest.mark.usefixtures("frozen"), so it is set before the data fixtures."""
    with time_machine.travel(request.module.NOW, tick=False):
        yield


@pytest.fixture
def user() -> User:
    return UserFactory()


@pytest.fixture
def client(user: User) -> APIClient:
    """An API client signed in as user. Overrides pytest-django's client:
    pages a browser opens take browser or api_client."""
    return signed_in(user)
