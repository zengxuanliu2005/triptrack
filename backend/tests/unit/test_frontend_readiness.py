import pytest

from app.main import (
    MAX_RESOURCE_URL_LENGTH,
    _normalize_resource_url,
    _parse_srcset_candidates,
    _ResourceUrlKind,
)


@pytest.mark.parametrize(
    ("value", "expected"),
    [
        (
            "/assets/a.png 1x, /assets/b.png 2x",
            ("/assets/a.png", "/assets/b.png"),
        ),
        (
            "/assets/a.png 400w, /assets/b.png 800w",
            ("/assets/a.png", "/assets/b.png"),
        ),
        (
            "/assets/a.png?v=1 1x, /assets/b.png#large 2x",
            ("/assets/a.png?v=1", "/assets/b.png#large"),
        ),
        (
            "data:image/svg+xml,%3Csvg%3E 1x, /assets/a.png 2x",
            ("data:image/svg+xml,%3Csvg%3E", "/assets/a.png"),
        ),
        (
            "/assets/a.png, /assets/b.png",
            ("/assets/a.png", "/assets/b.png"),
        ),
    ],
)
def test_parse_srcset_candidates(
    value: str,
    expected: tuple[str, ...],
) -> None:
    assert _parse_srcset_candidates(value) == expected


@pytest.mark.parametrize(
    "value",
    [
        "",
        ", /assets/a.png 1x",
        "/assets/a.png 1x,",
        "/assets/a.png 1x,, /assets/b.png 2x",
        "/assets/a.png 1x 2x",
        "/assets/a.png invalid",
        "/assets/a.png 0w",
        "/assets/a.png 0x",
        "/assets/a.png 1.x",
    ],
)
def test_rejects_malformed_srcset(value: str) -> None:
    assert _parse_srcset_candidates(value) is None


@pytest.mark.parametrize(
    "value",
    [
        "/assets/app.js",
        "/assets/app.js?v=123",
        "/assets/app.js#entry",
    ],
)
def test_normalizes_root_absolute_local_asset_urls(value: str) -> None:
    normalized = _normalize_resource_url(value)

    assert normalized.kind is _ResourceUrlKind.LOCAL_ASSET
    assert normalized.path == "/assets/app.js"


@pytest.mark.parametrize(
    "value",
    [
        "https://example.test/logo.svg",
        "HTTP://example.test/logo.svg",
        "data:image/svg+xml,%3Csvg%3E",
        "blob:https://example.test/id",
        "//cdn.example.test/app.js",
    ],
)
def test_classifies_external_resource_urls_without_loading_them(
    value: str,
) -> None:
    normalized = _normalize_resource_url(value)

    assert normalized.kind is _ResourceUrlKind.EXTERNAL
    assert normalized.path is None


@pytest.mark.parametrize(
    "value",
    [
        "/styles.css",
        "/vite.svg",
        "/favicon.ico",
        "/images/logo.png",
        "/manifest.webmanifest",
        "assets/app.js",
        "./assets/app.js",
        "../assets/app.js",
        "styles.css",
        "./logo.svg",
        "foo/assets/app.js",
        "./foo/../assets/app.js",
        "images/logo.svg",
        "#symbol",
        "%2Fassets/app.js",
    ],
)
def test_rejects_local_resources_outside_assets_namespace(value: str) -> None:
    normalized = _normalize_resource_url(value)

    assert normalized.kind is _ResourceUrlKind.INVALID
    assert normalized.path is None


@pytest.mark.parametrize(
    "value",
    [
        "/assets/../secret.js",
        "/assets/%2e%2e/secret.js",
        "/assets/%2E%2E/secret.js",
        "/assets/%252e%252e/secret.js",
        "/placeholder/../assets/missing.css",
        "/placeholder/%2e%2e/assets/missing.css",
        "/assets//app.js",
        "/assets\\app.js",
        "/assets/%5csecret.js",
        "/assets/%00secret.js",
        "/assets/%ZZ.js",
        "/assets/app.js\n",
        "javascript:alert(1)",
        "x" * (MAX_RESOURCE_URL_LENGTH + 1),
    ],
)
def test_rejects_unsafe_or_ambiguous_resource_urls(value: str) -> None:
    normalized = _normalize_resource_url(value)

    assert normalized.kind is _ResourceUrlKind.INVALID
    assert normalized.path is None
