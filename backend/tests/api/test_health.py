import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.version import APP_VERSION

SENSITIVE_KEYS = {
    "api_key",
    "database",
    "environment",
    "file_path",
    "home",
    "secret",
    "system_user",
}


def test_health_returns_the_stable_minimal_payload(test_settings: Settings) -> None:
    with TestClient(create_app(test_settings)) as client:
        response = client.get("/api/health")

    assert response.status_code == 200
    assert response.json() == {
        "status": "ok",
        "service": "triptrack",
        "version": APP_VERSION,
    }
    assert response.json()["version"]
    assert SENSITIVE_KEYS.isdisjoint(response.json())


def test_existing_api_path_rejects_an_unsupported_method(
    test_settings: Settings,
) -> None:
    with TestClient(create_app(test_settings)) as client:
        response = client.post("/api/health")

    assert response.status_code == 405
    assert response.headers["content-type"].startswith("application/json")
    assert response.json() == {"detail": "Method Not Allowed"}


@pytest.mark.parametrize("method", ["GET", "POST", "PATCH", "DELETE"])
def test_unknown_api_route_is_not_intercepted_by_frontend_fallback(
    test_settings: Settings,
    method: str,
) -> None:
    with TestClient(create_app(test_settings)) as client:
        response = client.request(method, "/api/not-found")

    assert response.status_code == 404
    assert response.headers["content-type"].startswith("application/json")
    assert response.json() == {"detail": "Not Found"}
    assert '<div id="root"></div>' not in response.text


def test_openapi_and_docs_remain_under_the_api_prefix(
    test_settings: Settings,
) -> None:
    application = create_app(test_settings)

    with TestClient(application) as client:
        openapi_response = client.get("/api/openapi.json")
        docs_response = client.get("/api/docs")

    openapi_document = openapi_response.json()

    assert application.version == APP_VERSION
    assert openapi_response.status_code == 200
    assert openapi_document["info"]["version"] == APP_VERSION
    assert "/api/health" in openapi_document["paths"]
    assert docs_response.status_code == 200
    assert "text/html" in docs_response.headers["content-type"]
    assert "oauth2RedirectUrl" not in docs_response.text
    assert "/docs/oauth2-redirect" not in {
        route.path for route in application.routes
    }
    assert all(
        route.path.startswith("/api") or route.path == "/assets"
        for route in application.routes
    )
