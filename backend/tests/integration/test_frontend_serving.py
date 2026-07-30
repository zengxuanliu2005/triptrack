from collections.abc import Callable
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from httpx2 import Response

from app.config import Settings
from app.main import create_app

JAVASCRIPT_NAME = "app-abc.js"
STYLESHEET_NAME = "app-def.css"
LOGO_NAME = "logo.svg"
JAVASCRIPT_CONTENT = "console.log('TripTrack')"
STYLESHEET_CONTENT = "body { margin: 0; }"
LOGO_CONTENT = "<svg><title>TripTrack</title></svg>"
INDEX_DOCUMENT = """<!doctype html>
<html lang="en">
  <body>
    <div id="root"></div>
    <script type="module" src="/assets/app-abc.js"></script>
    <link rel="stylesheet" href="/assets/app-def.css">
  </body>
</html>
"""
FRONTEND_UNAVAILABLE_RESPONSE = {
    "detail": {
        "code": "frontend_not_built",
        "message": (
            "Frontend build was missing or incomplete when this service "
            "started. Re-run `cd frontend && npm run build`, then restart "
            "FastAPI."
        ),
    }
}


def index_document_with_resources(*resource_markup: str) -> str:
    resources = "\n    ".join(resource_markup)
    return f"""<!doctype html>
<html lang="en">
  <body>
    <div id="root"></div>
    <script type="module" src="/assets/{JAVASCRIPT_NAME}"></script>
    {resources}
  </body>
</html>
"""


def write_test_index(
    dist_dir: Path,
    document: str = INDEX_DOCUMENT,
) -> None:
    dist_dir.mkdir(parents=True, exist_ok=True)
    (dist_dir / "index.html").write_text(document, encoding="utf-8")


def write_test_file(
    dist_dir: Path,
    relative_path: str,
    content: str,
) -> None:
    file_path = dist_dir / relative_path
    file_path.parent.mkdir(parents=True, exist_ok=True)
    file_path.write_text(content, encoding="utf-8")


def write_test_asset(
    dist_dir: Path,
    name: str,
    content: str,
) -> None:
    write_test_file(dist_dir, f"assets/{name}", content)


def write_test_assets(dist_dir: Path) -> None:
    write_test_asset(dist_dir, JAVASCRIPT_NAME, JAVASCRIPT_CONTENT)
    write_test_asset(dist_dir, STYLESHEET_NAME, STYLESHEET_CONTENT)


def build_test_dist(dist_dir: Path) -> None:
    write_test_index(dist_dir)
    write_test_assets(dist_dir)


def assert_frontend_unavailable(response: Response) -> None:
    assert response.status_code == 503
    assert response.json() == FRONTEND_UNAVAILABLE_RESPONSE


def test_serves_frontend_entry_static_asset_and_client_route(
    test_settings: Settings,
) -> None:
    build_test_dist(test_settings.frontend_dist_dir)
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")
        client_route_head = client.head("/future/client-route")
        client_route_post = client.post("/future/client-route")
        javascript_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")
        stylesheet_asset = client.get(f"/assets/{STYLESHEET_NAME}")

    assert application.state.frontend_ready is True
    assert root.status_code == 200
    assert root.text == INDEX_DOCUMENT
    assert f'src="/assets/{JAVASCRIPT_NAME}"' in root.text
    assert client_route.status_code == 200
    assert client_route.text == INDEX_DOCUMENT
    assert f'src="/assets/{JAVASCRIPT_NAME}"' in client_route.text
    assert f'src="assets/{JAVASCRIPT_NAME}"' not in client_route.text
    assert f'src="./assets/{JAVASCRIPT_NAME}"' not in client_route.text
    assert client_route_head.status_code == 200
    assert client_route_head.content == b""
    assert client_route_post.status_code == 404
    assert client_route_post.headers["content-type"].startswith("application/json")
    assert '<div id="root"></div>' not in client_route_post.text
    assert javascript_asset.status_code == 200
    assert javascript_asset.text == JAVASCRIPT_CONTENT
    assert javascript_asset.headers["content-type"].startswith(
        ("text/javascript", "application/javascript")
    )
    assert stylesheet_asset.status_code == 200
    assert stylesheet_asset.text == STYLESHEET_CONTENT
    assert stylesheet_asset.headers["content-type"].startswith("text/css")


def test_complete_build_accepts_only_assets_namespace_resources(
    test_settings: Settings,
) -> None:
    document = f"""<!doctype html>
<html>
  <body>
    <div id="root"></div>
    <script type="module" src="/assets/{JAVASCRIPT_NAME}"></script>
    <link rel="stylesheet" href="/assets/{STYLESHEET_NAME}">
    <img src="/assets/{LOGO_NAME}" alt="">
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_assets(test_settings.frontend_dist_dir)
    write_test_asset(
        test_settings.frontend_dist_dir,
        LOGO_NAME,
        LOGO_CONTENT,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")
        javascript_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")
        stylesheet_asset = client.get(f"/assets/{STYLESHEET_NAME}")
        logo_asset = client.get(f"/assets/{LOGO_NAME}")

    assert application.state.frontend_ready is True
    assert root.status_code == 200
    assert root.text == document
    assert client_route.status_code == 200
    assert client_route.text == document
    assert javascript_asset.status_code == 200
    assert stylesheet_asset.status_code == 200
    assert logo_asset.status_code == 200
    assert logo_asset.text == LOGO_CONTENT


def test_missing_static_assets_remain_404(test_settings: Settings) -> None:
    build_test_dist(test_settings.frontend_dist_dir)

    with TestClient(create_app(test_settings)) as client:
        missing_javascript = client.get("/assets/missing.js")
        missing_stylesheet_head = client.head("/assets/missing.css")

    assert missing_javascript.status_code == 404
    assert missing_javascript.json() == {"detail": "Not Found"}
    assert not missing_javascript.headers["content-type"].startswith("text/html")
    assert '<div id="root"></div>' not in missing_javascript.text
    assert missing_stylesheet_head.status_code == 404
    assert not missing_stylesheet_head.headers["content-type"].startswith("text/html")
    assert missing_stylesheet_head.content == b""


def test_disabled_swagger_oauth_route_falls_back_to_the_spa(
    test_settings: Settings,
) -> None:
    build_test_dist(test_settings.frontend_dist_dir)
    application = create_app(test_settings)

    with TestClient(application) as client:
        response = client.get("/docs/oauth2-redirect")

    assert "/docs/oauth2-redirect" not in {
        route.path for route in application.routes
    }
    assert response.status_code == 200
    assert response.text == INDEX_DOCUMENT
    assert "oauth2-redirect.html" not in response.text


@pytest.mark.parametrize(
    "partial_builder",
    [write_test_index, write_test_assets],
    ids=["index-without-assets", "assets-without-index"],
)
def test_incomplete_frontend_build_is_snapshotted_as_unavailable(
    test_settings: Settings,
    partial_builder: Callable[[Path], None],
) -> None:
    partial_builder(test_settings.frontend_dist_dir)
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")
        client_route_head = client.head("/future/client-route")
        existing_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")
        health = client.get("/api/health")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert_frontend_unavailable(client_route)
    assert client_route_head.status_code == 503
    assert client_route_head.content == b""
    assert existing_asset.status_code == 404
    assert existing_asset.json() == {"detail": "Not Found"}
    assert health.status_code == 200


@pytest.mark.parametrize(
    ("missing_asset_name", "present_asset_name", "present_asset_content"),
    [
        (JAVASCRIPT_NAME, STYLESHEET_NAME, STYLESHEET_CONTENT),
        (STYLESHEET_NAME, JAVASCRIPT_NAME, JAVASCRIPT_CONTENT),
    ],
    ids=["missing-javascript", "missing-stylesheet"],
)
def test_missing_referenced_asset_rejects_the_frontend_build(
    test_settings: Settings,
    missing_asset_name: str,
    present_asset_name: str,
    present_asset_content: str,
) -> None:
    write_test_index(test_settings.frontend_dist_dir)
    write_test_asset(
        test_settings.frontend_dist_dir,
        present_asset_name,
        present_asset_content,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")
        present_asset = client.get(f"/assets/{present_asset_name}")
        missing_asset = client.get(f"/assets/{missing_asset_name}")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert_frontend_unavailable(client_route)
    assert present_asset.status_code == 404
    assert present_asset.json() == {"detail": "Not Found"}
    assert missing_asset.status_code == 404
    assert missing_asset.json() == {"detail": "Not Found"}


@pytest.mark.parametrize(
    ("resource_markup", "asset_names"),
    [
        ('<IMG SRC="/assets/logo.svg">', ("logo.svg",)),
        (
            '<source srcset="/assets/source-small.png 1x, '
            '/assets/source-large.png 2x">',
            ("source-small.png", "source-large.png"),
        ),
        ('<video poster="/assets/poster.jpg"></video>', ("poster.jpg",)),
        ('<object data="/assets/document.bin"></object>', ("document.bin",)),
        (
            '<svg><use href="/assets/sprite.svg#pin"></use></svg>',
            ("sprite.svg",),
        ),
        (
            '<svg><use XLINK:HREF="/assets/xlink-sprite.svg#pin"></use></svg>',
            ("xlink-sprite.svg",),
        ),
        (
            '<link imagesrcset="/assets/preload-small.png 1x, '
            '/assets/preload-large.png 2x">',
            ("preload-small.png", "preload-large.png"),
        ),
        (
            '<triptrack-resource src="/assets/custom.bin"></triptrack-resource>',
            ("custom.bin",),
        ),
    ],
    ids=[
        "img-src-case-insensitive",
        "source-srcset",
        "video-poster",
        "object-data",
        "svg-use-href",
        "svg-use-xlink-href",
        "link-imagesrcset",
        "unknown-tag-src",
    ],
)
def test_all_resource_url_attributes_require_complete_local_assets(
    test_settings: Settings,
    resource_markup: str,
    asset_names: tuple[str, ...],
) -> None:
    document = index_document_with_resources(resource_markup)
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    incomplete_application = create_app(test_settings)

    with TestClient(incomplete_application) as client:
        incomplete_root = client.get("/")

    assert incomplete_application.state.frontend_ready is False
    assert_frontend_unavailable(incomplete_root)

    for asset_name in asset_names:
        write_test_asset(
            test_settings.frontend_dist_dir,
            asset_name,
            f"content for {asset_name}",
        )

    complete_application = create_app(test_settings)
    with TestClient(complete_application) as client:
        complete_root = client.get("/")
        asset_responses = [
            client.get(f"/assets/{asset_name}")
            for asset_name in asset_names
        ]

    assert complete_application.state.frontend_ready is True
    assert complete_root.status_code == 200
    assert complete_root.text == document
    assert all(response.status_code == 200 for response in asset_responses)


def test_zero_byte_entry_asset_rejects_the_frontend_build(
    test_settings: Settings,
) -> None:
    write_test_index(test_settings.frontend_dist_dir)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        "",
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        STYLESHEET_NAME,
        STYLESHEET_CONTENT,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")
        entry_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert_frontend_unavailable(client_route)
    assert entry_asset.status_code == 404
    assert entry_asset.json() == {"detail": "Not Found"}


@pytest.mark.parametrize(
    ("resource_markup", "asset_name"),
    [
        (
            f'<link rel="stylesheet" href="/assets/{STYLESHEET_NAME}">',
            STYLESHEET_NAME,
        ),
        ('<img src="/assets/empty.svg">', "empty.svg"),
        ('<img src="/assets/empty.png">', "empty.png"),
    ],
    ids=["stylesheet", "svg", "image"],
)
def test_zero_byte_referenced_asset_rejects_the_frontend_build(
    test_settings: Settings,
    resource_markup: str,
    asset_name: str,
) -> None:
    write_test_index(
        test_settings.frontend_dist_dir,
        index_document_with_resources(resource_markup),
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    write_test_asset(test_settings.frontend_dist_dir, asset_name, "")
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)


def test_empty_assets_directory_rejects_the_frontend_build(
    test_settings: Settings,
) -> None:
    write_test_index(test_settings.frontend_dist_dir)
    (test_settings.frontend_dist_dir / "assets").mkdir()
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)


def test_stale_unreferenced_assets_do_not_make_the_build_ready(
    test_settings: Settings,
) -> None:
    write_test_index(test_settings.frontend_dist_dir)
    write_test_asset(
        test_settings.frontend_dist_dir,
        "app-old.js",
        JAVASCRIPT_CONTENT,
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        "app-old.css",
        STYLESHEET_CONTENT,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)


def test_index_without_a_local_asset_entry_rejects_the_frontend_build(
    test_settings: Settings,
) -> None:
    document = """<!doctype html>
<html>
  <body>
    <div id="root"></div>
    <script type="module" src="https://cdn.example.test/app.js"></script>
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    (test_settings.frontend_dist_dir / "assets").mkdir()
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)


def test_local_non_module_script_does_not_satisfy_entry_requirement(
    test_settings: Settings,
) -> None:
    document = f"""<!doctype html>
<html>
  <body>
    <div id="root"></div>
    <script src="/assets/{JAVASCRIPT_NAME}"></script>
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)


def test_asset_query_and_fragment_do_not_affect_build_validation(
    test_settings: Settings,
) -> None:
    document = """<!doctype html>
<html>
  <body>
    <div id="root"></div>
    <script type="module" src="/assets/app-abc.js?v=123"></script>
    <link rel="stylesheet" href="/assets/app-def.css#main">
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_assets(test_settings.frontend_dist_dir)
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        javascript_asset = client.get(f"/assets/{JAVASCRIPT_NAME}?v=123")
        stylesheet_asset = client.get(f"/assets/{STYLESHEET_NAME}")

    assert application.state.frontend_ready is True
    assert root.status_code == 200
    assert javascript_asset.status_code == 200
    assert stylesheet_asset.status_code == 200


@pytest.mark.parametrize(
    "entry_url",
    [
        f"assets/{JAVASCRIPT_NAME}",
        f"./assets/{JAVASCRIPT_NAME}",
        f"../assets/{JAVASCRIPT_NAME}",
    ],
    ids=["bare-relative", "dot-relative", "parent-relative"],
)
def test_route_relative_entry_asset_rejects_the_frontend_build(
    test_settings: Settings,
    entry_url: str,
) -> None:
    document = f"""<!doctype html>
<html>
  <body>
    <div id="root"></div>
    <script src="{entry_url}" TYPE="MODULE"></script>
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_assets(test_settings.frontend_dist_dir)
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")
        javascript_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert_frontend_unavailable(client_route)
    assert javascript_asset.status_code == 404
    assert javascript_asset.json() == {"detail": "Not Found"}


@pytest.mark.parametrize(
    ("resource_markup", "relative_file_path", "file_content"),
    [
        (
            '<img src="assets/logo.svg">',
            "assets/logo.svg",
            LOGO_CONTENT,
        ),
        (
            f'<link rel="stylesheet" href="./assets/{STYLESHEET_NAME}">',
            f"assets/{STYLESHEET_NAME}",
            STYLESHEET_CONTENT,
        ),
        (
            '<link rel="stylesheet" href="styles.css">',
            "styles.css",
            STYLESHEET_CONTENT,
        ),
        (
            '<img src="./logo.svg" alt="">',
            "logo.svg",
            LOGO_CONTENT,
        ),
    ],
    ids=[
        "relative-assets-image",
        "dot-relative-assets-stylesheet",
        "relative-root-stylesheet",
        "dot-relative-root-image",
    ],
)
def test_route_relative_non_entry_asset_rejects_the_frontend_build(
    test_settings: Settings,
    resource_markup: str,
    relative_file_path: str,
    file_content: str,
) -> None:
    document = index_document_with_resources(resource_markup)
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    write_test_file(
        test_settings.frontend_dist_dir,
        relative_file_path,
        file_content,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert_frontend_unavailable(client_route)


@pytest.mark.parametrize(
    ("resource_markup", "root_file_name", "root_file_content"),
    [
        (
            '<link rel="stylesheet" href="/styles.css">',
            "styles.css",
            STYLESHEET_CONTENT,
        ),
        (
            '<img src="/logo.svg" alt="">',
            "logo.svg",
            LOGO_CONTENT,
        ),
        (
            '<link rel="icon" href="/favicon.ico">',
            "favicon.ico",
            "not an actual icon",
        ),
        (
            '<link rel="manifest" href="/manifest.webmanifest">',
            "manifest.webmanifest",
            '{"name":"TripTrack"}',
        ),
    ],
    ids=[
        "root-stylesheet",
        "root-image",
        "root-favicon",
        "root-manifest",
    ],
)
def test_root_local_resource_outside_assets_rejects_the_frontend_build(
    test_settings: Settings,
    resource_markup: str,
    root_file_name: str,
    root_file_content: str,
) -> None:
    document = index_document_with_resources(resource_markup)
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    write_test_file(
        test_settings.frontend_dist_dir,
        root_file_name,
        root_file_content,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        client_route = client.get("/future/client-route")
        javascript_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert_frontend_unavailable(client_route)
    assert javascript_asset.status_code == 404
    assert javascript_asset.json() == {"detail": "Not Found"}


def test_srcset_requires_every_local_candidate(
    test_settings: Settings,
) -> None:
    document = index_document_with_resources(
        '<img srcset="/assets/small.png 1x, /assets/large.png 2x">'
    )
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        "small.png",
        "small image",
    )
    application_missing_candidate = create_app(test_settings)

    with TestClient(application_missing_candidate) as client:
        missing_candidate_root = client.get("/")

    assert application_missing_candidate.state.frontend_ready is False
    assert_frontend_unavailable(missing_candidate_root)

    write_test_asset(
        test_settings.frontend_dist_dir,
        "large.png",
        "large image",
    )
    complete_application = create_app(test_settings)

    with TestClient(complete_application) as client:
        complete_root = client.get("/")
        small_asset = client.get("/assets/small.png")
        large_asset = client.get("/assets/large.png")

    assert complete_application.state.frontend_ready is True
    assert complete_root.status_code == 200
    assert small_asset.status_code == 200
    assert large_asset.status_code == 200


def test_srcset_rejects_a_root_local_candidate_outside_assets(
    test_settings: Settings,
) -> None:
    document = index_document_with_resources(
        '<img srcset="/assets/small.png 1x, /image-b.png 2x">'
    )
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        "small.png",
        "small image",
    )
    write_test_file(
        test_settings.frontend_dist_dir,
        "image-b.png",
        "root image",
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        javascript_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert javascript_asset.status_code == 404
    assert javascript_asset.json() == {"detail": "Not Found"}


def test_srcset_ignores_data_url_but_checks_local_candidate(
    test_settings: Settings,
) -> None:
    document = index_document_with_resources(
        '<img srcset="data:image/svg+xml,%3Csvg%3E 1x, '
        '/assets/local.png?v=1#preview 2x">'
    )
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        "local.png",
        "local image",
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        local_asset = client.get("/assets/local.png?v=1")

    assert application.state.frontend_ready is True
    assert root.status_code == 200
    assert local_asset.status_code == 200


@pytest.mark.parametrize(
    "resource_markup",
    [
        '<img src="">',
        '<img srcset="">',
        '<img srcset="/assets/a.png 1x,">',
        '<img srcset="/assets/a.png invalid">',
        '<img src="/assets/a.png&#10;">',
    ],
    ids=[
        "empty-single-url",
        "empty-srcset",
        "empty-srcset-candidate",
        "invalid-srcset-descriptor",
        "control-character-in-url",
    ],
)
def test_invalid_resource_attribute_rejects_the_frontend_build(
    test_settings: Settings,
    resource_markup: str,
) -> None:
    write_test_index(
        test_settings.frontend_dist_dir,
        index_document_with_resources(resource_markup),
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)


@pytest.mark.parametrize(
    "unsafe_asset_url",
    [
        "/assets/../secret.js",
        "/assets/%2e%2e/secret.js",
        "/assets/%2E%2E/secret.js",
        "/assets/%252e%252e/secret.js",
        "/assets/%2e%2e%2fsecret.js",
        "/placeholder/../assets/missing.css",
        "/placeholder/%2e%2e/assets/missing.css",
    ],
    ids=[
        "plain-traversal",
        "encoded-lowercase-segment",
        "encoded-uppercase-segment",
        "double-encoded-segment",
        "encoded-slash",
        "dot-segment-before-assets",
        "encoded-dot-segment-before-assets",
    ],
)
def test_asset_path_traversal_rejects_the_frontend_build(
    test_settings: Settings,
    unsafe_asset_url: str,
) -> None:
    document = f"""<!doctype html>
<html>
  <body>
    <div id="root"></div>
    <script type="module" src="/assets/{JAVASCRIPT_NAME}"></script>
    <link rel="stylesheet" href="{unsafe_asset_url}">
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    (test_settings.frontend_dist_dir / "secret.js").write_text(
        "do not read",
        encoding="utf-8",
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        local_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)
    assert local_asset.status_code == 404
    assert local_asset.json() == {"detail": "Not Found"}
    assert "do not read" not in root.text
    assert "do not read" not in local_asset.text


def test_external_assets_are_ignored_when_a_local_entry_is_complete(
    test_settings: Settings,
) -> None:
    document = f"""<!doctype html>
<html>
  <body>
    <div id="root"></div>
    <script type="module" src="/assets/{JAVASCRIPT_NAME}"></script>
    <img src="https://example.test/logo.svg">
    <script src="//cdn.example.test/optional.js"></script>
    <img src="data:image/svg+xml;base64,PHN2Zy8+">
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")
        javascript_asset = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application.state.frontend_ready is True
    assert root.status_code == 200
    assert root.text == document
    assert javascript_asset.status_code == 200


def test_embedded_css_and_javascript_urls_are_outside_m0_validation(
    test_settings: Settings,
) -> None:
    document = f"""<!doctype html>
<html>
  <head>
    <style>.logo {{ background: url("/assets/not-checked-in-css.svg"); }}</style>
  </head>
  <body>
    <div id="root" style="background: url('/assets/not-checked-inline.png')"></div>
    <script type="module" src="/assets/{JAVASCRIPT_NAME}"></script>
    <script>const ignored = "/assets/not-checked-in-javascript.js";</script>
  </body>
</html>
"""
    write_test_index(test_settings.frontend_dist_dir, document)
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is True
    assert root.status_code == 200
    assert root.text == document


def test_unreadable_index_document_rejects_the_frontend_build(
    test_settings: Settings,
) -> None:
    dist_dir = test_settings.frontend_dist_dir
    dist_dir.mkdir(parents=True)
    (dist_dir / "index.html").write_bytes(b"\xff")
    (dist_dir / "assets").mkdir()
    application = create_app(test_settings)

    with TestClient(application) as client:
        root = client.get("/")

    assert application.state.frontend_ready is False
    assert_frontend_unavailable(root)


def test_removing_root_local_reference_requires_a_new_application(
    test_settings: Settings,
) -> None:
    invalid_document = index_document_with_resources(
        '<link rel="stylesheet" href="/styles.css">'
    )
    valid_document = index_document_with_resources()
    write_test_index(
        test_settings.frontend_dist_dir,
        invalid_document,
    )
    write_test_asset(
        test_settings.frontend_dist_dir,
        JAVASCRIPT_NAME,
        JAVASCRIPT_CONTENT,
    )
    write_test_file(
        test_settings.frontend_dist_dir,
        "styles.css",
        STYLESHEET_CONTENT,
    )
    application_started_with_invalid_reference = create_app(test_settings)

    with TestClient(application_started_with_invalid_reference) as client:
        root_before_fix = client.get("/")
        write_test_index(
            test_settings.frontend_dist_dir,
            valid_document,
        )
        root_after_fix = client.get("/")
        client_route_after_fix = client.get("/future/client-route")
        asset_after_fix = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application_started_with_invalid_reference.state.frontend_ready is False
    assert_frontend_unavailable(root_before_fix)
    assert_frontend_unavailable(root_after_fix)
    assert_frontend_unavailable(client_route_after_fix)
    assert asset_after_fix.status_code == 404
    assert asset_after_fix.json() == {"detail": "Not Found"}

    application_restarted_after_fix = create_app(test_settings)

    with TestClient(application_restarted_after_fix) as client:
        root_after_restart = client.get("/")
        client_route_after_restart = client.get("/future/client-route")
        asset_after_restart = client.get(f"/assets/{JAVASCRIPT_NAME}")

    assert application_restarted_after_fix.state.frontend_ready is True
    assert root_after_restart.status_code == 200
    assert root_after_restart.text == valid_document
    assert client_route_after_restart.status_code == 200
    assert client_route_after_restart.text == valid_document
    assert asset_after_restart.status_code == 200
    assert asset_after_restart.text == JAVASCRIPT_CONTENT


@pytest.mark.parametrize(
    "initial_javascript_content",
    [None, ""],
    ids=["missing-entry", "zero-byte-entry"],
)
def test_late_referenced_asset_requires_a_new_application(
    test_settings: Settings,
    initial_javascript_content: str | None,
) -> None:
    write_test_index(test_settings.frontend_dist_dir)
    write_test_asset(
        test_settings.frontend_dist_dir,
        STYLESHEET_NAME,
        STYLESHEET_CONTENT,
    )
    if initial_javascript_content is not None:
        write_test_asset(
            test_settings.frontend_dist_dir,
            JAVASCRIPT_NAME,
            initial_javascript_content,
        )
    application_started_with_partial_build = create_app(test_settings)

    with TestClient(application_started_with_partial_build) as client:
        before_build = client.get("/future/client-route")
        write_test_asset(
            test_settings.frontend_dist_dir,
            JAVASCRIPT_NAME,
            JAVASCRIPT_CONTENT,
        )
        root_after_build = client.get("/")
        client_route_after_build = client.get("/future/client-route")
        javascript_after_build = client.get(f"/assets/{JAVASCRIPT_NAME}")
        stylesheet_after_build = client.get(f"/assets/{STYLESHEET_NAME}")
        health_after_build = client.get("/api/health")
        missing_api_after_build = client.get("/api/not-found")
        health_post_after_build = client.post("/api/health")

    assert application_started_with_partial_build.state.frontend_ready is False
    assert_frontend_unavailable(before_build)
    assert_frontend_unavailable(root_after_build)
    assert_frontend_unavailable(client_route_after_build)
    assert javascript_after_build.status_code == 404
    assert javascript_after_build.json() == {"detail": "Not Found"}
    assert stylesheet_after_build.status_code == 404
    assert stylesheet_after_build.json() == {"detail": "Not Found"}
    assert health_after_build.status_code == 200
    assert missing_api_after_build.status_code == 404
    assert missing_api_after_build.json() == {"detail": "Not Found"}
    assert health_post_after_build.status_code == 405
    assert health_post_after_build.json() == {"detail": "Method Not Allowed"}

    application_restarted_after_build = create_app(test_settings)

    with TestClient(application_restarted_after_build) as client:
        root_after_restart = client.get("/")
        client_route_after_restart = client.get("/future/client-route")
        javascript_after_restart = client.get(f"/assets/{JAVASCRIPT_NAME}")
        stylesheet_after_restart = client.get(f"/assets/{STYLESHEET_NAME}")
        missing_asset_after_restart = client.get("/assets/missing.js")

    assert application_restarted_after_build.state.frontend_ready is True
    assert root_after_restart.status_code == 200
    assert root_after_restart.text == INDEX_DOCUMENT
    assert client_route_after_restart.status_code == 200
    assert client_route_after_restart.text == INDEX_DOCUMENT
    assert javascript_after_restart.status_code == 200
    assert javascript_after_restart.text == JAVASCRIPT_CONTENT
    assert stylesheet_after_restart.status_code == 200
    assert stylesheet_after_restart.text == STYLESHEET_CONTENT
    assert missing_asset_after_restart.status_code == 404
    assert missing_asset_after_restart.json() == {"detail": "Not Found"}
