import logging

import pytest
from rest_framework.test import APIClient

from pushit.core.errors import ValidationFailed, api_exception_handler, refused

pytestmark = pytest.mark.urls("tests.core.error_urls")


def error_of(response) -> dict:
    return response.json()["error"]


def test_not_found_maps_to_404_not_found(api_client: APIClient) -> None:
    response = api_client.get("/not-found")

    assert response.status_code == 404
    assert error_of(response) == {"code": "not_found", "message": "no such post"}


def test_limit_reached_maps_to_403_limit_reached(api_client: APIClient) -> None:
    response = api_client.get("/limit")

    assert response.status_code == 403
    assert error_of(response)["code"] == "limit_reached"


def test_validation_failed_carries_its_fields(api_client: APIClient) -> None:
    response = api_client.get("/invalid")

    assert response.status_code == 400
    assert error_of(response) == {
        "code": "validation",
        "message": "bad",
        "fields": {"caption": ["empty"]},
    }


def test_serializer_errors_become_validation_with_fields(
    api_client: APIClient,
) -> None:
    response = api_client.post("/validate", {"email": "nope"}, format="json")

    assert response.status_code == 400
    assert error_of(response)["code"] == "validation"
    # Codes, as API.md §2 shows; DRF's sentences are English prose.
    assert error_of(response)["fields"] == {"email": ["invalid"]}


def test_nested_serializer_errors_give_each_code_once(api_client: APIClient) -> None:
    body = {
        "platforms": ["youtube", "vine"],
        "copies": [{"platform": "vine"}, {"platform": "myspace", "text": "Hi"}],
    }

    response = api_client.post("/validate-nested", body, format="json")

    assert error_of(response)["fields"] == {
        "platforms": ["invalid_choice"],
        "copies": ["invalid_choice", "required"],
    }


def test_an_error_with_no_field_keeps_its_code(api_client: APIClient) -> None:
    response = api_client.post("/refuse")

    assert error_of(response)["fields"] == {"non_field_errors": ["not_now"]}


def test_django_http404_maps_to_not_found(api_client: APIClient) -> None:
    response = api_client.get("/http404")

    assert response.status_code == 404
    assert error_of(response)["code"] == "not_found"


def test_missing_credentials_map_to_unauthorized(api_client: APIClient) -> None:
    response = api_client.get("/private")

    assert response.status_code == 401
    assert error_of(response)["code"] == "unauthorized"


def test_unexpected_errors_become_a_500_envelope(api_client: APIClient) -> None:
    response = api_client.get("/crash")

    assert response.status_code == 500
    assert error_of(response)["code"] == "server_error"
    assert "boom" not in response.content.decode()


def test_an_unexpected_error_is_logged_with_its_own_traceback(
    caplog: pytest.LogCaptureFixture,
) -> None:
    error = RuntimeError("boom")

    # Called outside any `except`: the log must not rely on the one DRF is in.
    api_exception_handler(error, {"view": "CrashView"})

    (logged,) = [r for r in caplog.records if r.levelno == logging.ERROR]
    assert logged.exc_info is not None
    assert logged.exc_info[1] is error


def test_a_refusal_names_its_field_and_codes() -> None:
    error = refused("platforms", "notConnected", "paidPlanRequired")

    assert isinstance(error, ValidationFailed)
    assert (error.message, error.fields) == (
        "platforms: notConnected, paidPlanRequired",
        {"platforms": ["notConnected", "paidPlanRequired"]},
    )
