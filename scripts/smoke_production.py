from __future__ import annotations

import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit

from fastapi.testclient import TestClient

REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
BACKEND_ROOT = REPOSITORY_ROOT / "backend"
FRONTEND_DIST_DIR = REPOSITORY_ROOT / "frontend" / "dist"

sys.path.insert(0, str(BACKEND_ROOT))

from app.config import (  # noqa: E402
    DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    Settings,
)
from app.main import (  # noqa: E402
    FRONTEND_ASSETS_PREFIX,
    _normalize_resource_url,
    _parse_frontend_resource_references,
    _ResourceUrlKind,
    create_app,
)
from app.version import APP_VERSION  # noqa: E402


def require(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def main() -> None:
    temporary_directory = TemporaryDirectory(
        prefix="triptrack-production-smoke-"
    )
    temporary_path = Path(temporary_directory.name)
    require(
        (FRONTEND_DIST_DIR / "index.html").is_file(),
        "frontend/dist/index.html is missing; run the frontend build first",
    )
    references = _parse_frontend_resource_references(
        FRONTEND_DIST_DIR / "index.html"
    )
    require(
        references is not None,
        "frontend/dist/index.html resource references could not be parsed",
    )

    root_absolute_asset_references = []
    for reference in references:
        normalized_url = _normalize_resource_url(reference.url)
        require(
            normalized_url.kind is not _ResourceUrlKind.INVALID,
            "frontend/dist/index.html contains an unsupported local resource URL",
        )
        if normalized_url.kind is not _ResourceUrlKind.LOCAL_ASSET:
            continue

        raw_path = urlsplit(reference.url.strip()).path
        require(
            raw_path.startswith(FRONTEND_ASSETS_PREFIX),
            "a local frontend build resource did not use root-absolute /assets/",
        )
        root_absolute_asset_references.append(reference)

    require(
        any(
            reference.is_script_entry
            for reference in root_absolute_asset_references
        ),
        "frontend/dist/index.html has no root-absolute local module entry",
    )

    settings = Settings(
        app_env="production",
        app_host="127.0.0.1",
        app_port=8000,
        frontend_dist_dir=FRONTEND_DIST_DIR,
        database_path=temporary_path / "travel.db",
        database_busy_timeout_ms=DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    )
    application = create_app(settings)
    require(
        application.version == APP_VERSION,
        "FastAPI application metadata did not use APP_VERSION",
    )
    require(
        application.state.frontend_ready is True,
        "the production app did not snapshot the complete frontend build",
    )

    with TestClient(application) as client:
        require(
            application.state.migration_status.current_version == 3,
            "the production app did not migrate its isolated database",
        )
        health = client.get("/api/health")
        require(health.status_code == 200, "/api/health did not return 200")
        health_payload = health.json()
        require(
            health_payload
            == {
                "status": "ok",
                "service": "triptrack",
                "version": APP_VERSION,
            },
            "/api/health returned an unexpected payload",
        )
        require(bool(health_payload["version"]), "/api/health version was empty")

        trips = client.get("/api/trips")
        require(
            trips.status_code == 200 and trips.json() == [],
            "the empty production smoke database did not return an empty trip list",
        )
        invalid_trip = client.get("/api/trips/not-a-uuid")
        require(
            invalid_trip.status_code == 422
            and invalid_trip.json().get("error", {}).get("code")
            == "validation_error",
            "the read API did not return the structured validation error",
        )

        openapi = client.get("/api/openapi.json")
        require(openapi.status_code == 200, "/api/openapi.json did not return 200")
        openapi_version = openapi.json()["info"]["version"]
        require(
            openapi_version == health_payload["version"] == APP_VERSION,
            "OpenAPI and health versions did not match APP_VERSION",
        )

        health_post = client.post("/api/health")
        require(
            health_post.status_code == 405,
            "POST /api/health did not preserve method-not-allowed semantics",
        )

        root = client.get("/")
        require(root.status_code == 200, "the frontend root did not return 200")
        require(
            '<div id="root"></div>' in root.text,
            "the frontend root did not return the Vite entry document",
        )

        for reference in root_absolute_asset_references:
            normalized_url = _normalize_resource_url(reference.url)
            require(
                normalized_url.path is not None,
                "a validated frontend asset did not have a normalized path",
            )
            referenced_asset = client.get(normalized_url.path)
            require(
                referenced_asset.status_code == 200,
                "an index-referenced frontend asset was not served",
            )
            require(
                bool(referenced_asset.content),
                "an index-referenced frontend asset was empty",
            )

        client_route = client.get("/m0/client-route")
        require(
            client_route.status_code == 200,
            "a frontend client route was not served by the SPA fallback",
        )
        require(
            client_route.text == root.text,
            "the frontend client route did not return the entry document",
        )

        client_route_head = client.head("/m0/client-route")
        require(
            client_route_head.status_code == 200,
            "HEAD on a frontend client route failed",
        )

        client_route_post = client.post("/m0/client-route")
        require(
            client_route_post.status_code == 404,
            "POST on a frontend client route did not remain a 404",
        )
        require(
            '<div id="root"></div>' not in client_route_post.text,
            "POST on a frontend client route returned the entry document",
        )

        for method in ("GET", "POST", "PATCH", "DELETE"):
            missing_api = client.request(method, "/api/not-found")
            require(
                missing_api.status_code == 404,
                f"{method} on an unknown API route did not return 404",
            )
            require(
                missing_api.headers.get("content-type", "").startswith(
                    "application/json"
                ),
                f"{method} on an unknown API route was intercepted by the frontend",
            )
            require(
                '<div id="root"></div>' not in missing_api.text,
                f"{method} on an unknown API route returned the entry document",
            )

        oauth_redirect = client.get("/docs/oauth2-redirect")
        require(
            oauth_redirect.status_code == 200,
            "the disabled Swagger OAuth path did not fall back to the frontend",
        )
        require(
            oauth_redirect.text == root.text,
            "the disabled Swagger OAuth path returned backend helper HTML",
        )

        expected_asset_types = {
            ".js": ("text/javascript", "application/javascript"),
            ".css": ("text/css",),
        }
        for suffix, content_types in expected_asset_types.items():
            asset = next(
                (
                    path
                    for path in (FRONTEND_DIST_DIR / "assets").iterdir()
                    if path.is_file() and path.suffix == suffix
                ),
                None,
            )
            require(
                asset is not None,
                f"the frontend build did not produce a {suffix} asset",
            )
            asset_response = client.get(f"/assets/{asset.name}")
            require(
                asset_response.status_code == 200,
                f"the built {suffix} asset was not served",
            )
            require(
                asset_response.headers.get("content-type", "").startswith(
                    content_types
                ),
                f"the built {suffix} asset had an incorrect content type",
            )
            require(
                bool(asset_response.content),
                f"the built {suffix} asset was empty",
            )

        missing_javascript = client.get("/assets/missing.js")
        require(
            missing_javascript.status_code == 404,
            "a missing JavaScript asset did not return 404",
        )
        require(
            not missing_javascript.headers.get("content-type", "").startswith(
                "text/html"
            ),
            "a missing JavaScript asset returned HTML",
        )
        require(
            '<div id="root"></div>' not in missing_javascript.text,
            "a missing JavaScript asset returned the SPA entry document",
        )

        missing_stylesheet_head = client.head("/assets/missing.css")
        require(
            missing_stylesheet_head.status_code == 404,
            "HEAD on a missing stylesheet did not return 404",
        )
        require(
            not missing_stylesheet_head.headers.get(
                "content-type", ""
            ).startswith("text/html"),
            "HEAD on a missing stylesheet returned an HTML content type",
        )

    print("PASS consistent application, OpenAPI, and health versions")
    print("PASS startup frontend-ready snapshot and route boundaries")
    print("PASS unknown /api route matrix")
    print("PASS disabled Swagger OAuth redirect")
    print("PASS real Vite build has only external or verified /assets/ resources")
    print("PASS built JS/CSS assets and missing-asset 404 boundary")
    print("PASS production smoke used an isolated temporary SQLite database")
    temporary_directory.cleanup()
    require(
        not temporary_path.exists(),
        "the production smoke temporary database directory was not cleaned",
    )


if __name__ == "__main__":
    main()
