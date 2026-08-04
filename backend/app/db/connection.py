from __future__ import annotations

import sqlite3
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path

from app.config import (
    DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    validate_test_database_path,
)


class DatabaseUnavailableError(RuntimeError):
    """Raised when SQLite cannot be opened or safely configured."""


class DatabaseDataIntegrityError(RuntimeError):
    """Raised when persisted data cannot satisfy the public read schema."""


def prepare_database_path(
    database_path: str | Path,
    *,
    require_temporary: bool = False,
) -> Path:
    """Resolve a database path and create its parent directory when safe."""

    resolved_path = Path(database_path).expanduser().resolve()
    if require_temporary:
        resolved_path = validate_test_database_path(resolved_path)

    try:
        resolved_path.parent.mkdir(parents=True, exist_ok=True)
    except OSError as error:
        raise DatabaseUnavailableError(
            "The database directory could not be prepared."
        ) from error

    if not resolved_path.parent.is_dir():
        raise DatabaseUnavailableError(
            "The database parent path is not a directory."
        )

    return resolved_path


def _open_database(
    database_path: Path,
    *,
    busy_timeout_ms: int,
    allow_create: bool,
) -> sqlite3.Connection:
    connection: sqlite3.Connection | None = None
    try:
        open_mode = "rwc" if allow_create else "rw"
        connection = sqlite3.connect(
            f"{database_path.as_uri()}?mode={open_mode}",
            timeout=busy_timeout_ms / 1_000,
            isolation_level=None,
            uri=True,
        )
        connection.row_factory = sqlite3.Row
        connection.execute("PRAGMA foreign_keys = ON")
        connection.execute(f"PRAGMA busy_timeout = {busy_timeout_ms}")
        journal_mode = connection.execute(
            "PRAGMA journal_mode = WAL"
        ).fetchone()

        foreign_keys = connection.execute(
            "PRAGMA foreign_keys"
        ).fetchone()
        configured_timeout = connection.execute(
            "PRAGMA busy_timeout"
        ).fetchone()
        if (
            journal_mode is None
            or str(journal_mode[0]).casefold() != "wal"
            or foreign_keys is None
            or foreign_keys[0] != 1
            or configured_timeout is None
            or configured_timeout[0] != busy_timeout_ms
        ):
            raise DatabaseUnavailableError(
                "The database connection could not be configured safely."
            )
    except (OSError, sqlite3.Error) as error:
        if connection is not None:
            connection.close()
        raise DatabaseUnavailableError(
            "The database is currently unavailable."
        ) from error
    except DatabaseUnavailableError:
        if connection is not None:
            connection.close()
        raise

    return connection


@contextmanager
def existing_database_connection(
    database_path: str | Path,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> Iterator[sqlite3.Connection]:
    """Open an existing database without ever creating a replacement file."""

    if not 1 <= busy_timeout_ms <= 60_000:
        raise ValueError("busy_timeout_ms must be between 1 and 60000")

    resolved_path = Path(database_path).expanduser().resolve()
    connection = _open_database(
        resolved_path,
        busy_timeout_ms=busy_timeout_ms,
        allow_create=False,
    )
    try:
        yield connection
    finally:
        connection.close()


@contextmanager
def migration_database_connection(
    database_path: str | Path,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> Iterator[sqlite3.Connection]:
    """Open or create a database exclusively for the migration runner."""

    if not 1 <= busy_timeout_ms <= 60_000:
        raise ValueError("busy_timeout_ms must be between 1 and 60000")

    resolved_path = Path(database_path).expanduser().resolve()
    connection = _open_database(
        resolved_path,
        busy_timeout_ms=busy_timeout_ms,
        allow_create=True,
    )
    try:
        yield connection
    finally:
        connection.close()
