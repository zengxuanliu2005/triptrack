from pathlib import Path

import pytest

from app.config import (
    PRODUCTION_DATABASE_PATH,
    validate_test_database_path,
)


def test_accepts_a_database_inside_pytest_temporary_directory(tmp_path: Path) -> None:
    database_path = tmp_path / "triptrack-test.db"

    assert validate_test_database_path(database_path) == database_path.resolve()


def test_rejects_the_production_database_path() -> None:
    with pytest.raises(ValueError, match="must never target"):
        validate_test_database_path(PRODUCTION_DATABASE_PATH)


def test_rejects_a_database_outside_the_allowed_temporary_root(
    tmp_path: Path,
) -> None:
    unsafe_path = Path("/var/tmp/triptrack-test.db")

    with pytest.raises(ValueError, match="temporary directory"):
        validate_test_database_path(unsafe_path, temporary_root=tmp_path)
