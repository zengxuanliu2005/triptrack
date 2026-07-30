from __future__ import annotations

import os
import tempfile
from dataclasses import dataclass
from pathlib import Path

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_FRONTEND_DIST_DIR = REPOSITORY_ROOT / "frontend" / "dist"
PRODUCTION_DATABASE_PATH = (REPOSITORY_ROOT / "data" / "travel.db").resolve()


def _repository_relative_path(raw_path: str) -> Path:
    path = Path(raw_path).expanduser()
    if not path.is_absolute():
        path = REPOSITORY_ROOT / path
    return path.resolve()


@dataclass(frozen=True, slots=True)
class Settings:
    app_env: str
    app_host: str
    app_port: int
    frontend_dist_dir: Path

    @classmethod
    def from_environment(cls) -> Settings:
        raw_port = os.environ.get("APP_PORT", "8000")
        try:
            app_port = int(raw_port)
        except ValueError as error:
            raise ValueError("APP_PORT must be an integer") from error

        if not 1 <= app_port <= 65535:
            raise ValueError("APP_PORT must be between 1 and 65535")

        return cls(
            app_env=os.environ.get("APP_ENV", "development"),
            app_host=os.environ.get("APP_HOST", "127.0.0.1"),
            app_port=app_port,
            frontend_dist_dir=_repository_relative_path(
                os.environ.get(
                    "FRONTEND_DIST_DIR",
                    str(DEFAULT_FRONTEND_DIST_DIR),
                )
            ),
        )


def validate_test_database_path(
    raw_path: str | Path,
    *,
    temporary_root: Path | None = None,
) -> Path:
    """Return a safe test database path or reject a non-temporary target."""

    resolved_path = Path(raw_path).expanduser().resolve()
    if resolved_path == PRODUCTION_DATABASE_PATH:
        raise ValueError("tests must never target data/travel.db")

    allowed_root = (
        temporary_root.resolve()
        if temporary_root is not None
        else Path(tempfile.gettempdir()).resolve()
    )

    try:
        resolved_path.relative_to(allowed_root)
    except ValueError as error:
        message = "test databases must be located in a temporary directory"
        raise ValueError(message) from error

    return resolved_path
