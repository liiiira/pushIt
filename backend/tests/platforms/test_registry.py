"""Who speaks for each platform (docs/BACKEND.md §5, Sandbox platforms).

The sandbox stands in for every platform in local runs and tests. Production
never uses it: a platform without a real adapter is unavailable there.
"""

import os
import subprocess
import sys
from typing import Any

import pytest
from django.test import Client
from rest_framework.test import APIClient

from pushit.core.choices import Platform
from pushit.platforms import registry
from pushit.platforms.sandbox import SandboxAdapter
from tests.users.factories import UserFactory


@pytest.fixture
def no_sandbox(settings: Any) -> None:
    settings.PLATFORMS_SANDBOX = False


def test_the_sandbox_stands_in_for_every_platform_in_tests() -> None:
    for platform in Platform:
        assert registry.is_available(platform)
        assert isinstance(registry.adapter_for(platform), SandboxAdapter)


@pytest.mark.usefixtures("no_sandbox")
def test_without_the_sandbox_a_platform_with_no_adapter_is_unavailable() -> None:
    assert not registry.is_available(Platform.YOUTUBE)
    with pytest.raises(registry.PlatformUnavailableError):
        registry.adapter_for(Platform.YOUTUBE)


@pytest.mark.django_db
@pytest.mark.usefixtures("no_sandbox")
def test_connecting_an_unavailable_platform_is_refused_before_any_plan_rule() -> None:
    client = APIClient()
    client.force_authenticate(UserFactory())

    # X on Free would be `limit_reached`: a request that can never work is
    # refused first, so the app never offers an upgrade for it.
    response = client.post(
        "/api/v1/accounts/connect",
        {"platform": "x", "mode": "automatic"},
        format="json",
    )

    assert response.status_code == 400
    error = response.json()["error"]
    assert (error["code"], error["fields"]) == (
        "validation",
        {"platform": ["unavailable"]},
    )


@pytest.mark.django_db
@pytest.mark.usefixtures("no_sandbox")
def test_the_sandbox_consent_page_is_gone_without_the_sandbox() -> None:
    response = Client().get("/oauth/sandbox/consent", {"state": "anything"})

    assert response.status_code == 404


def test_production_refuses_the_platform_sandbox() -> None:
    env = os.environ | {
        "DJANGO_SECRET_KEY": "x" * 50,
        "FIELD_ENCRYPTION_KEYS": "y3JSXq4wUiWs86pDWq8a_1f5Ps1fQjp8avdYbsLkPss=",
        "DJANGO_ALLOWED_HOSTS": "api.pushit.app",
        "PLATFORMS_SANDBOX": "true",
    }
    result = subprocess.run(
        [sys.executable, "-c", "import config.settings.prod"],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )

    assert "PLATFORMS_SANDBOX must be off in production" in result.stderr
