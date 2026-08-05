from __future__ import annotations

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from dataclasses import dataclass
from enum import StrEnum
from html.parser import HTMLParser
from pathlib import Path
from typing import Literal
from urllib.parse import unquote, urlsplit

from fastapi import FastAPI, Request
from fastapi.exception_handlers import http_exception_handler
from fastapi.responses import FileResponse, JSONResponse, Response
from pydantic import BaseModel
from starlette.exceptions import HTTPException as StarletteHTTPException
from starlette.staticfiles import StaticFiles

from app.api.errors import register_error_handlers
from app.api.itinerary import register_itinerary_routes
from app.api.read import register_read_routes
from app.config import Settings
from app.db.migrations import migrate_database
from app.version import APP_VERSION

FRONTEND_ASSETS_PATH = "/assets"
FRONTEND_ASSETS_PREFIX = f"{FRONTEND_ASSETS_PATH}/"
SINGLE_RESOURCE_URL_ATTRIBUTES = frozenset(
    {"src", "href", "poster", "data", "xlink:href"}
)
MULTI_RESOURCE_URL_ATTRIBUTES = frozenset({"srcset", "imagesrcset"})
EXTERNAL_RESOURCE_SCHEMES = frozenset({"http", "https", "data", "blob"})
ASCII_WHITESPACE = frozenset(" \t\n\f\r")
HEX_DIGITS = frozenset("0123456789abcdefABCDEF")
MAX_RESOURCE_URL_LENGTH = 8_192
MAX_SRCSET_LENGTH = 32_768
MAX_SRCSET_CANDIDATES = 64
MAX_PERCENT_DECODE_ROUNDS = 4


@dataclass(frozen=True)
class _FrontendResourceReference:
    url: str
    is_script_entry: bool


class _ResourceUrlKind(StrEnum):
    EXTERNAL = "external"
    LOCAL_ASSET = "local_asset"
    INVALID = "invalid"


@dataclass(frozen=True)
class _NormalizedResourceUrl:
    kind: _ResourceUrlKind
    path: str | None = None


def _srcset_descriptor_is_valid(descriptor: str) -> bool:
    parts = descriptor.split()
    if not parts:
        return True
    if len(parts) != 1:
        return False

    value = parts[0]
    if value.endswith("w"):
        width = value[:-1]
        return width.isdigit() and int(width) > 0

    if value.endswith("x"):
        density = value[:-1]
        if not density or density.count(".") > 1:
            return False
        if "." in density:
            whole, fraction = density.split(".", 1)
            if not fraction.isdigit() or (whole and not whole.isdigit()):
                return False
        elif not density.isdigit():
            return False
        return float(density) > 0

    return False


def _parse_srcset_candidates(value: str) -> tuple[str, ...] | None:
    """Parse a conservative srcset subset without implementing a browser parser."""
    if not value or len(value) > MAX_SRCSET_LENGTH:
        return None

    candidates: list[str] = []
    position = 0
    just_consumed_separator = False

    while position < len(value):
        while position < len(value) and value[position] in ASCII_WHITESPACE:
            position += 1

        if position == len(value):
            break
        if value[position] == ",":
            return None

        just_consumed_separator = False
        url_start = position
        while (
            position < len(value)
            and value[position] not in ASCII_WHITESPACE
        ):
            position += 1

        candidate_url = value[url_start:position]
        if candidate_url.endswith(","):
            if candidate_url.endswith(",,"):
                return None
            candidate_url = candidate_url[:-1]
            if not candidate_url:
                return None
            candidates.append(candidate_url)
            just_consumed_separator = True
        else:
            while (
                position < len(value)
                and value[position] in ASCII_WHITESPACE
            ):
                position += 1

            descriptor_start = position
            while position < len(value) and value[position] != ",":
                position += 1
            descriptor = value[descriptor_start:position].strip()
            if not _srcset_descriptor_is_valid(descriptor):
                return None

            candidates.append(candidate_url)
            if position < len(value):
                position += 1
                just_consumed_separator = True

        if len(candidates) > MAX_SRCSET_CANDIDATES:
            return None

    if not candidates or just_consumed_separator:
        return None
    return tuple(candidates)


class _FrontendResourceReferenceParser(HTMLParser):
    """Collect resource URL attributes, excluding embedded CSS and JS text."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.references: list[_FrontendResourceReference] = []
        self.is_valid = True

    def handle_starttag(
        self,
        tag: str,
        attrs: list[tuple[str, str | None]],
    ) -> None:
        normalized_attrs = [
            (attribute_name.casefold(), value)
            for attribute_name, value in attrs
        ]
        is_module_script = tag.casefold() == "script" and any(
            attribute_name == "type"
            and value is not None
            and value.strip().casefold() == "module"
            for attribute_name, value in normalized_attrs
        )

        for attribute_name, value in normalized_attrs:
            if attribute_name in SINGLE_RESOURCE_URL_ATTRIBUTES:
                if value is None or not value.strip():
                    self.is_valid = False
                    continue
                self.references.append(
                    _FrontendResourceReference(
                        url=value,
                        is_script_entry=(
                            is_module_script and attribute_name == "src"
                        ),
                    )
                )
                continue

            if attribute_name not in MULTI_RESOURCE_URL_ATTRIBUTES:
                continue
            if value is None:
                self.is_valid = False
                continue

            candidate_urls = _parse_srcset_candidates(value)
            if candidate_urls is None:
                self.is_valid = False
                continue
            self.references.extend(
                _FrontendResourceReference(
                    url=candidate_url,
                    is_script_entry=False,
                )
                for candidate_url in candidate_urls
            )


class HealthResponse(BaseModel):
    status: Literal["ok"]
    service: Literal["triptrack"]
    version: str


def _safe_static_file(dist_dir: Path, requested_path: str) -> Path | None:
    candidate = (dist_dir / requested_path).resolve()
    try:
        candidate.relative_to(dist_dir)
    except ValueError:
        return None
    return candidate if candidate.is_file() else None


def _is_api_path(path: str) -> bool:
    return path == "/api" or path.startswith("/api/")


def _is_frontend_asset_path(path: str) -> bool:
    return path == FRONTEND_ASSETS_PATH or path.startswith(FRONTEND_ASSETS_PREFIX)


def _is_readable_regular_file(
    path: Path,
    *,
    require_nonempty: bool,
) -> bool:
    if path.is_symlink() or not path.is_file():
        return False

    try:
        if require_nonempty and path.stat().st_size <= 0:
            return False
        with path.open("rb"):
            return True
    except OSError:
        return False


def _parse_frontend_resource_references(
    index_path: Path,
) -> list[_FrontendResourceReference] | None:
    if not _is_readable_regular_file(index_path, require_nonempty=True):
        return None

    try:
        index_document = index_path.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        return None

    parser = _FrontendResourceReferenceParser()
    try:
        parser.feed(index_document)
        parser.close()
    except (AssertionError, ValueError):
        return None

    return parser.references if parser.is_valid else None


def _has_invalid_percent_escape(value: str) -> bool:
    position = 0
    while True:
        position = value.find("%", position)
        if position < 0:
            return False
        if (
            position + 2 >= len(value)
            or value[position + 1] not in HEX_DIGITS
            or value[position + 2] not in HEX_DIGITS
        ):
            return True
        position += 3


def _contains_unsafe_url_character(value: str) -> bool:
    return any(
        character == "\\"
        or ord(character) < 32
        or ord(character) == 127
        for character in value
    )


def _decode_url_path(path: str) -> str | None:
    current = path
    for _ in range(MAX_PERCENT_DECODE_ROUNDS):
        if (
            _contains_unsafe_url_character(current)
            or _has_invalid_percent_escape(current)
        ):
            return None

        try:
            decoded = unquote(current, errors="strict")
        except UnicodeError:
            return None

        if _contains_unsafe_url_character(decoded):
            return None
        if decoded == current:
            return decoded
        current = decoded

    return None


def _normalize_resource_url(resource_url: str) -> _NormalizedResourceUrl:
    stripped_url = resource_url.strip()
    if (
        not stripped_url
        or len(resource_url) > MAX_RESOURCE_URL_LENGTH
        or _contains_unsafe_url_character(resource_url)
    ):
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)

    try:
        parsed_url = urlsplit(stripped_url)
    except ValueError:
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)

    scheme = parsed_url.scheme.casefold()
    if scheme:
        if scheme in EXTERNAL_RESOURCE_SCHEMES:
            return _NormalizedResourceUrl(_ResourceUrlKind.EXTERNAL)
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)
    if parsed_url.netloc:
        return _NormalizedResourceUrl(_ResourceUrlKind.EXTERNAL)

    # The same entry document is served at every client-route depth. Local
    # resource URLs therefore have to be root-absolute so browser resolution
    # cannot depend on the current document URL.
    if not parsed_url.path.startswith("/"):
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)

    decoded_path = _decode_url_path(parsed_url.path)
    if decoded_path is None or not decoded_path.startswith("/"):
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)

    if (
        decoded_path.startswith("//")
        or "//" in decoded_path
    ):
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)

    path_segments = decoded_path.split("/")
    if any(segment in {".", ".."} for segment in path_segments):
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)

    normalized_path = decoded_path
    if normalized_path == FRONTEND_ASSETS_PATH:
        return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)
    if normalized_path.startswith(FRONTEND_ASSETS_PREFIX):
        return _NormalizedResourceUrl(
            _ResourceUrlKind.LOCAL_ASSET,
            normalized_path,
        )
    return _NormalizedResourceUrl(_ResourceUrlKind.INVALID)


def _resolve_asset_path(
    normalized_asset_path: str,
    assets_root: Path,
) -> Path | None:
    relative_path = normalized_asset_path.removeprefix(
        FRONTEND_ASSETS_PREFIX
    )
    if not relative_path or relative_path == normalized_asset_path:
        return None

    candidate = assets_root / relative_path
    try:
        if candidate.is_symlink():
            return None
        resolved_candidate = candidate.resolve()
        resolved_candidate.relative_to(assets_root)
    except (OSError, RuntimeError, ValueError):
        return None

    return resolved_candidate


def _frontend_build_is_ready(
    dist_dir: Path,
    index_path: Path,
    assets_dir: Path,
) -> bool:
    if (
        not dist_dir.is_dir()
        or assets_dir.is_symlink()
        or not assets_dir.is_dir()
    ):
        return False

    try:
        assets_root = assets_dir.resolve(strict=True)
        assets_root.relative_to(dist_dir)
    except (OSError, RuntimeError, ValueError):
        return False

    references = _parse_frontend_resource_references(index_path)
    if references is None:
        return False

    has_local_script_entry = False
    for reference in references:
        normalized_url = _normalize_resource_url(reference.url)
        if normalized_url.kind is _ResourceUrlKind.INVALID:
            return False

        if normalized_url.kind is _ResourceUrlKind.EXTERNAL:
            continue
        if (
            normalized_url.kind is not _ResourceUrlKind.LOCAL_ASSET
            or normalized_url.path is None
        ):
            return False

        asset_path = _resolve_asset_path(normalized_url.path, assets_root)
        if asset_path is None or not _is_readable_regular_file(
            asset_path,
            require_nonempty=True,
        ):
            return False
        if reference.is_script_entry:
            has_local_script_entry = True

    return has_local_script_entry


def _frontend_unavailable_response() -> JSONResponse:
    return JSONResponse(
        status_code=503,
        content={
            "detail": {
                "code": "frontend_not_built",
                "message": (
                    "Frontend build was missing or incomplete when this service "
                    "started. Re-run `cd frontend && npm run build`, then "
                    "restart FastAPI."
                ),
            }
        },
    )


def _frontend_response(
    dist_dir: Path,
    index_path: Path,
    requested_path: str,
) -> Response:
    static_file = _safe_static_file(dist_dir, requested_path)
    if static_file is not None:
        return FileResponse(static_file)

    return FileResponse(index_path)


def create_app(settings: Settings | None = None) -> FastAPI:
    current_settings = settings or Settings.from_environment()
    dist_dir = current_settings.frontend_dist_dir.resolve()
    index_path = dist_dir / "index.html"
    assets_dir = dist_dir / "assets"
    frontend_ready = _frontend_build_is_ready(
        dist_dir,
        index_path,
        assets_dir,
    )

    @asynccontextmanager
    async def lifespan(application: FastAPI) -> AsyncIterator[None]:
        migration_status = migrate_database(
            current_settings.database_path,
            busy_timeout_ms=current_settings.database_busy_timeout_ms,
            require_temporary=current_settings.app_env.casefold() == "test",
        )
        application.state.migration_status = migration_status
        yield

    application = FastAPI(
        title="TripTrack API",
        version=APP_VERSION,
        docs_url="/api/docs",
        openapi_url="/api/openapi.json",
        redoc_url=None,
        swagger_ui_oauth2_redirect_url=None,
        lifespan=lifespan,
    )
    application.state.frontend_ready = frontend_ready
    application.state.settings = current_settings
    register_error_handlers(application)

    @application.get("/api/health", response_model=HealthResponse)
    def health() -> HealthResponse:
        return HealthResponse(
            status="ok",
            service="triptrack",
            version=APP_VERSION,
        )

    register_read_routes(application)
    register_itinerary_routes(application)

    if frontend_ready:
        application.mount(
            FRONTEND_ASSETS_PATH,
            StaticFiles(directory=assets_dir),
            name="frontend-assets",
        )

    @application.exception_handler(StarletteHTTPException)
    async def handle_http_exception(
        request: Request,
        exception: StarletteHTTPException,
    ) -> Response:
        should_serve_frontend = (
            exception.status_code == 404
            and request.method in {"GET", "HEAD"}
            and not _is_api_path(request.url.path)
            and not _is_frontend_asset_path(request.url.path)
        )
        if not should_serve_frontend:
            return await http_exception_handler(request, exception)

        if not frontend_ready:
            return _frontend_unavailable_response()

        requested_path = request.url.path.removeprefix("/")
        return _frontend_response(dist_dir, index_path, requested_path)

    return application


app = create_app()
