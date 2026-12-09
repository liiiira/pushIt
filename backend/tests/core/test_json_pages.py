from rest_framework.test import APIClient


def test_unknown_paths_answer_with_the_json_envelope(api_client: APIClient) -> None:
    response = api_client.get("/api/v1/no-such-endpoint")

    assert response.status_code == 404
    assert response["Content-Type"] == "application/json"
    assert response.json()["error"]["code"] == "not_found"
