from __future__ import annotations

import re
import sqlite3
from dataclasses import dataclass
from pathlib import Path

from app.config import DEFAULT_DATABASE_BUSY_TIMEOUT_MS
from app.db.connection import (
    DatabaseUnavailableError,
    existing_database_connection,
    migration_database_connection,
    prepare_database_path,
)

BACKEND_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_MIGRATIONS_DIR = BACKEND_ROOT / "migrations"
MIGRATION_FILENAME = re.compile(
    r"^(?P<version>[0-9]{4})_(?P<name>[a-z0-9_]+)\.sql$"
)
INITIAL_MIGRATION_FILENAME = "0001_core_schema.sql"
REQUIRED_CORE_TABLES = frozenset(
    {"trips", "days", "places", "itinerary_items", "trip_events"}
)
TRIP_EVENTS_MIGRATION_VERSION = 3
PROJECTION_LINKS_MIGRATION_VERSION = 4
REQUIRED_PROJECTION_LINK_COLUMNS = frozenset({"event_id", "event_role"})
REQUIRED_PROJECTION_LINK_OBJECTS = {
    "index_itinerary_items_event_role_unique": "index",
    "trigger_itinerary_items_event_link_pair_insert": "trigger",
    "trigger_itinerary_items_event_link_pair_update": "trigger",
    "trigger_itinerary_items_event_trip_insert": "trigger",
    "trigger_itinerary_items_event_trip_update": "trigger",
    "trigger_days_event_trip_update": "trigger",
    "trigger_trip_events_projection_trip_update": "trigger",
    "trigger_itinerary_items_event_role_insert": "trigger",
    "trigger_itinerary_items_event_role_update": "trigger",
    "trigger_trip_events_projection_role_update": "trigger",
}
CREATE_MIGRATION_TABLE_SQL = """
CREATE TABLE IF NOT EXISTS schema_migrations (
    version INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    applied_at TEXT NOT NULL
        DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
"""


class MigrationError(RuntimeError):
    """Raised when migration files or the database migration state are invalid."""


@dataclass(frozen=True, slots=True)
class Migration:
    version: int
    name: str
    path: Path


@dataclass(frozen=True, slots=True)
class MigrationStatus:
    current_version: int
    latest_version: int
    applied_versions: tuple[int, ...]


def discover_migrations(
    migrations_dir: Path = DEFAULT_MIGRATIONS_DIR,
) -> tuple[Migration, ...]:
    """Return validated migrations in strict, consecutive version order."""

    try:
        if not migrations_dir.is_dir():
            raise MigrationError("The migration set is unavailable.")
        candidates = sorted(migrations_dir.glob("*.sql"))
    except OSError as error:
        raise MigrationError("Migration files could not be listed.") from error

    if not candidates:
        raise MigrationError("The migration set does not contain any migrations.")

    migrations: list[Migration] = []
    for candidate in candidates:
        if not candidate.is_file():
            raise MigrationError("Every migration must be a regular file.")
        match = MIGRATION_FILENAME.fullmatch(candidate.name)
        if match is None:
            raise MigrationError(
                "Migration filenames must use NNNN_descriptive_name.sql."
            )
        migrations.append(
            Migration(
                version=int(match.group("version")),
                name=match.group("name"),
                path=candidate,
            )
        )

    if migrations[0].path.name != INITIAL_MIGRATION_FILENAME:
        raise MigrationError(
            "The required initial core schema migration is missing."
        )
    versions = [migration.version for migration in migrations]
    expected_versions = list(range(1, len(migrations) + 1))
    if versions != expected_versions:
        raise MigrationError(
            "Migration versions must start at 0001 and be consecutive."
        )

    return tuple(migrations)


def _ensure_migration_table(connection: sqlite3.Connection) -> None:
    try:
        connection.execute("BEGIN IMMEDIATE")
        connection.execute(CREATE_MIGRATION_TABLE_SQL)
        connection.commit()
    except sqlite3.Error as error:
        if connection.in_transaction:
            connection.rollback()
        raise MigrationError(
            "The migration version table could not be initialized."
        ) from error


def _applied_migrations(
    connection: sqlite3.Connection,
) -> tuple[tuple[int, str], ...]:
    try:
        rows = connection.execute(
            """
            SELECT version, name
            FROM schema_migrations
            ORDER BY version
            """
        ).fetchall()
    except sqlite3.Error as error:
        raise MigrationError("Migration state could not be read.") from error

    return tuple((int(row["version"]), str(row["name"])) for row in rows)


def _ensure_check_constraints_enforced(
    connection: sqlite3.Connection,
) -> None:
    connection.execute("PRAGMA ignore_check_constraints = OFF")
    state = connection.execute(
        "PRAGMA ignore_check_constraints"
    ).fetchone()
    if state is None or int(state[0]) != 0:
        raise sqlite3.DatabaseError(
            "SQLite CHECK constraint enforcement could not be enabled."
        )


def _apply_migration(
    connection: sqlite3.Connection,
    migration: Migration,
) -> None:
    try:
        _ensure_check_constraints_enforced(connection)
    except sqlite3.Error as error:
        try:
            connection.close()
        except BaseException:
            safety_note = (
                "SQLite CHECK constraint safety preflight failed, and the "
                "migration connection could not be closed; the connection "
                "must not be reused."
            )
        else:
            safety_note = (
                "SQLite CHECK constraint safety preflight failed; the "
                "migration connection was closed and invalidated."
            )
        error.add_note(safety_note)
        wrapped_error = MigrationError(
            f"Migration {migration.version:04d} could not be applied."
        )
        wrapped_error.add_note(safety_note)
        raise wrapped_error from error

    try:
        migration_sql = migration.path.read_text(encoding="utf-8")
    except (OSError, UnicodeError) as error:
        raise MigrationError("A migration file could not be read.") from error

    transaction_sql = (
        "BEGIN IMMEDIATE;\n"
        f"{migration_sql.rstrip()}\n"
        "INSERT INTO schema_migrations (version, name) "
        f"VALUES ({migration.version}, '{migration.name}');\n"
        "COMMIT;\n"
    )

    migration_error: BaseException | None = None
    safety_error: BaseException | None = None
    safety_notes: list[str] = []
    try:
        connection.executescript(transaction_sql)
    except BaseException as error:
        migration_error = error
        if connection.in_transaction:
            try:
                connection.rollback()
            except BaseException:
                error.add_note(
                    "The failed migration transaction could not be rolled back."
                )
    finally:
        try:
            _ensure_check_constraints_enforced(connection)
        except BaseException as error:
            safety_error = error
            try:
                connection.close()
            except BaseException:
                safety_notes.append(
                    "SQLite CHECK constraint safety cleanup failed, and the "
                    "migration connection could not be closed; the connection "
                    "must not be reused."
                )
            else:
                safety_notes.append(
                    "SQLite CHECK constraint safety cleanup failed; the "
                    "migration connection was closed and invalidated."
                )
            if migration_error is not None:
                for note in safety_notes:
                    migration_error.add_note(note)

    if migration_error is not None:
        if not isinstance(migration_error, sqlite3.Error):
            raise migration_error
        wrapped_error = MigrationError(
            f"Migration {migration.version:04d} could not be applied."
        )
        for note in safety_notes:
            wrapped_error.add_note(note)
        raise wrapped_error from migration_error

    if safety_error is not None:
        cleanup_error = MigrationError(
            f"Migration {migration.version:04d} transaction completed, but "
            "SQLite CHECK constraint safety cleanup failed. Migration history "
            "must be inspected using a new connection."
        )
        for note in safety_notes:
            cleanup_error.add_note(note)
        raise cleanup_error from safety_error


def _validate_required_schema(
    connection: sqlite3.Connection,
    *,
    required_tables: frozenset[str],
) -> None:
    placeholders = ", ".join("?" for _ in required_tables)
    try:
        rows = connection.execute(
            f"""
            SELECT name
            FROM sqlite_master
            WHERE type = 'table' AND name IN ({placeholders})
            """,
            tuple(sorted(required_tables)),
        ).fetchall()
    except sqlite3.Error as error:
        raise MigrationError(
            "The migrated database schema could not be verified."
        ) from error

    available_tables = {str(row["name"]) for row in rows}
    if available_tables != required_tables:
        raise MigrationError(
            "The migrated database is missing required core tables."
        )


def _validate_projection_link_schema(connection: sqlite3.Connection) -> None:
    try:
        columns = {
            str(row["name"])
            for row in connection.execute(
                "PRAGMA table_info(itinerary_items)"
            ).fetchall()
        }
        object_names = tuple(sorted(REQUIRED_PROJECTION_LINK_OBJECTS))
        placeholders = ", ".join("?" for _ in object_names)
        objects = {
            str(row["name"]): str(row["type"])
            for row in connection.execute(
                f"""
                SELECT name, type
                FROM sqlite_master
                WHERE name IN ({placeholders})
                """,
                object_names,
            ).fetchall()
        }
        foreign_keys = {
            (
                str(row["from"]),
                str(row["table"]),
                str(row["to"]),
                str(row["on_delete"]),
            )
            for row in connection.execute(
                "PRAGMA foreign_key_list(itinerary_items)"
            ).fetchall()
        }
    except sqlite3.Error as error:
        raise MigrationError(
            "The projection link schema could not be verified."
        ) from error

    if (
        not REQUIRED_PROJECTION_LINK_COLUMNS.issubset(columns)
        or objects != REQUIRED_PROJECTION_LINK_OBJECTS
        or ("event_id", "trip_events", "id", "CASCADE") not in foreign_keys
    ):
        raise MigrationError(
            "The migrated database is missing required projection link schema."
        )


def migrate_database(
    database_path: str | Path,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    migrations_dir: Path = DEFAULT_MIGRATIONS_DIR,
    require_temporary: bool = False,
) -> MigrationStatus:
    """Apply every pending forward migration and return the final state."""

    migrations = discover_migrations(migrations_dir)
    resolved_path = prepare_database_path(
        database_path,
        require_temporary=require_temporary,
    )

    try:
        with migration_database_connection(
            resolved_path,
            busy_timeout_ms=busy_timeout_ms,
        ) as connection:
            _ensure_migration_table(connection)
            applied = _applied_migrations(connection)
            available_by_version = {
                migration.version: migration for migration in migrations
            }

            for version, name in applied:
                available = available_by_version.get(version)
                if available is None or available.name != name:
                    raise MigrationError(
                        "Applied migration state does not match migration files."
                    )

            applied_sequence = tuple(version for version, _ in applied)
            expected_sequence = tuple(
                range(1, len(applied_sequence) + 1)
            )
            if applied_sequence != expected_sequence:
                raise MigrationError(
                    "Applied migrations must form a consecutive prefix."
                )

            applied_versions = {version for version, _ in applied}
            for migration in migrations:
                if migration.version not in applied_versions:
                    _apply_migration(connection, migration)

            final_applied = _applied_migrations(connection)
            required_tables = REQUIRED_CORE_TABLES
            if migrations[-1].version < TRIP_EVENTS_MIGRATION_VERSION:
                required_tables = REQUIRED_CORE_TABLES - {"trip_events"}
            _validate_required_schema(
                connection,
                required_tables=required_tables,
            )
            if migrations[-1].version >= PROJECTION_LINKS_MIGRATION_VERSION:
                _validate_projection_link_schema(connection)
    except DatabaseUnavailableError:
        raise

    versions = tuple(version for version, _ in final_applied)
    return MigrationStatus(
        current_version=max(versions, default=0),
        latest_version=max((migration.version for migration in migrations), default=0),
        applied_versions=versions,
    )


def get_migration_status(
    database_path: str | Path,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    migrations_dir: Path = DEFAULT_MIGRATIONS_DIR,
) -> MigrationStatus:
    """Read migration status without applying or deleting schema."""

    migrations = discover_migrations(migrations_dir)
    try:
        with existing_database_connection(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
        ) as connection:
            table_exists = connection.execute(
                """
                SELECT 1
                FROM sqlite_master
                WHERE type = 'table' AND name = 'schema_migrations'
                """
            ).fetchone()
            applied = (
                _applied_migrations(connection)
                if table_exists is not None
                else ()
            )
    except sqlite3.Error as error:
        raise MigrationError("Migration state could not be read.") from error

    versions = tuple(version for version, _ in applied)
    return MigrationStatus(
        current_version=max(versions, default=0),
        latest_version=max((migration.version for migration in migrations), default=0),
        applied_versions=versions,
    )
