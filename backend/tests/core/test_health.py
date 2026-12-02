import pytest
from django.db import DatabaseError
from rest_framework.test import APIClient

HEALTH_URL = "/api/v1/health"


@pytest.mark.django_db
def test_health_reports_ok_without_authentication(api_client: APIClient) -> None:
    response = api_client.get(HEALTH_URL)

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


@pytest.mark.django_db
def test_health_reports_unavailable_when_the_database_fails(
    api_client: APIClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    def broken_check() -> None:
        raise DatabaseError

    monkeypatch.setattr("pushit.core.views.check_database", broken_check)

    response = api_client.get(HEALTH_URL)

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
