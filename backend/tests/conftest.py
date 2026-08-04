from __future__ import annotations

from pathlib import Path

import pytest

from app.config import (
    DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    REPOSITORY_ROOT,
    Settings,
    validate_test_database_path,
)
from app.db.migrations import migrate_database

DATA_DIRECTORY = REPOSITORY_ROOT / "data"


def _data_directory_snapshot() -> tuple[tuple[str, int, int, int], ...]:
    snapshot: list[tuple[str, int, int, int]] = []
    for path in sorted(DATA_DIRECTORY.rglob("*")):
        metadata = path.stat()
        snapshot.append(
            (
                str(path.relative_to(DATA_DIRECTORY)),
                metadata.st_mode,
                metadata.st_size,
                metadata.st_mtime_ns,
            )
        )
    return tuple(snapshot)


@pytest.fixture(scope="session", autouse=True)
def production_data_directory_is_unchanged() -> None:
    before = _data_directory_snapshot()
    yield
    assert _data_directory_snapshot() == before


@pytest.fixture
def database_path(tmp_path: Path) -> Path:
    return validate_test_database_path(tmp_path / "travel.db")


@pytest.fixture
def test_settings(tmp_path: Path, database_path: Path) -> Settings:
    return Settings(
        app_env="test",
        app_host="127.0.0.1",
        app_port=8000,
        frontend_dist_dir=tmp_path / "dist",
        database_path=database_path,
        database_busy_timeout_ms=DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    )


@pytest.fixture
def migrated_database(database_path: Path) -> Path:
    migrate_database(database_path, require_temporary=True)
    return database_path
