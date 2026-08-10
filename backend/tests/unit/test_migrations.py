from __future__ import annotations

import shutil
import sqlite3
from datetime import datetime
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

import app.main as main_module
from app.config import Settings
from app.db.connection import (
    DatabaseUnavailableError,
    existing_database_connection,
)
from app.db.migrations import (
    DEFAULT_MIGRATIONS_DIR,
    MigrationError,
    MigrationStatus,
    discover_migrations,
    get_migration_status,
    migrate_database,
)
from app.main import create_app

EXPECTED_TABLES = {
    "schema_migrations",
    "trips",
    "days",
    "places",
    "itinerary_items",
    "trip_events",
}
FUTURE_TABLES = {
    "day_notes",
    "alternative_items",
    "route_segments",
}


def _table_names(database_path: Path) -> set[str]:
    with existing_database_connection(database_path) as connection:
        rows = connection.execute(
            """
            SELECT name
            FROM sqlite_master
            WHERE type = 'table'
            """
        ).fetchall()
    return {str(row["name"]) for row in rows}


def test_migration_applies_the_core_schema_to_an_empty_database(
    database_path: Path,
) -> None:
    assert not database_path.exists()

    result = migrate_database(database_path, require_temporary=True)

    assert result.current_version == 4
    assert result.latest_version == 4
    assert result.applied_versions == (1, 2, 3, 4)
    assert _table_names(database_path) == EXPECTED_TABLES
    assert FUTURE_TABLES.isdisjoint(_table_names(database_path))


def test_migration_discovery_rejects_a_missing_directory(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "missing-migrations"

    with pytest.raises(MigrationError) as caught:
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    assert not database_path.exists()
    assert str(migrations_dir) not in str(caught.value)


def test_migration_discovery_rejects_a_regular_file(
    tmp_path: Path,
) -> None:
    migrations_path = tmp_path / "migrations"
    migrations_path.write_text("not a directory", encoding="utf-8")

    with pytest.raises(MigrationError):
        discover_migrations(migrations_path)


def test_migration_discovery_rejects_an_empty_directory(
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "migrations"
    migrations_dir.mkdir()

    with pytest.raises(MigrationError, match="does not contain"):
        discover_migrations(migrations_dir)


def test_migration_discovery_requires_the_named_initial_migration(
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "migrations"
    migrations_dir.mkdir()
    shutil.copyfile(
        DEFAULT_MIGRATIONS_DIR / "0001_core_schema.sql",
        migrations_dir / "0001_other_schema.sql",
    )

    with pytest.raises(MigrationError, match="initial core schema"):
        discover_migrations(migrations_dir)


def test_migration_discovery_rejects_a_later_version_without_0001(
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "migrations"
    migrations_dir.mkdir()
    shutil.copyfile(
        DEFAULT_MIGRATIONS_DIR / "0001_core_schema.sql",
        migrations_dir / "0002_later.sql",
    )

    with pytest.raises(MigrationError, match="initial core schema"):
        discover_migrations(migrations_dir)


def test_migration_discovery_rejects_malformed_filenames(
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "migrations"
    migrations_dir.mkdir()
    (migrations_dir / "0001-Core.sql").write_text(
        "SELECT 1;",
        encoding="utf-8",
    )

    with pytest.raises(MigrationError, match="filenames"):
        discover_migrations(migrations_dir)


def test_migration_status_is_queryable_and_timestamped_in_utc(
    migrated_database: Path,
) -> None:
    status = get_migration_status(migrated_database)

    with existing_database_connection(migrated_database) as connection:
        rows = connection.execute(
            """
            SELECT version, name, applied_at
            FROM schema_migrations
            ORDER BY version
            """
        ).fetchall()

    assert status.current_version == status.latest_version == 4
    assert status.applied_versions == (1, 2, 3, 4)
    assert [
        (row["version"], row["name"])
        for row in rows
    ] == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
        (3, "trip_events"),
        (4, "projection_links"),
    ]
    for row in rows:
        applied_at = datetime.fromisoformat(
            str(row["applied_at"]).replace("Z", "+00:00")
        )
        assert applied_at.utcoffset() is not None


def test_migration_status_does_not_create_a_missing_database(
    tmp_path: Path,
) -> None:
    database_path = tmp_path / "missing" / "travel.db"

    with pytest.raises(DatabaseUnavailableError):
        get_migration_status(database_path)

    assert not database_path.exists()
    assert not database_path.parent.exists()


def test_repeated_migration_does_not_reapply_schema(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        first_records = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name, applied_at
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]

    result = migrate_database(
        migrated_database,
        require_temporary=True,
    )

    with existing_database_connection(migrated_database) as connection:
        records = connection.execute(
            """
            SELECT version, name, applied_at
            FROM schema_migrations
            """
        ).fetchall()

    assert result.applied_versions == (1, 2, 3, 4)
    assert [tuple(row) for row in records] == first_records


def test_claimed_version_without_core_tables_fails_schema_validation(
    database_path: Path,
) -> None:
    with sqlite3.connect(database_path) as connection:
        connection.execute(
            """
            CREATE TABLE schema_migrations (
                version INTEGER PRIMARY KEY,
                name TEXT NOT NULL,
                applied_at TEXT NOT NULL
            )
            """
        )
        connection.executemany(
            """
            INSERT INTO schema_migrations (version, name, applied_at)
            VALUES (?, ?, '2026-07-30T12:00:00.000Z')
            """,
            [
                (1, "core_schema"),
                (2, "place_provider_metadata"),
                (3, "trip_events"),
                (4, "projection_links"),
            ],
        )

    with pytest.raises(MigrationError, match="required core tables"):
        migrate_database(database_path, require_temporary=True)


def test_current_history_with_missing_trip_events_fails_schema_validation(
    database_path: Path,
) -> None:
    migrated = migrate_database(database_path, require_temporary=True)
    assert migrated.applied_versions == (1, 2, 3, 4)

    with existing_database_connection(database_path) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES ('trip-before-corruption', 'Preserved trip',
                    '2026-08-01', '2026-08-01', 'Asia/Shanghai')
            """
        )
        history_before = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name, applied_at
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        trip_before = tuple(
            connection.execute(
                "SELECT * FROM trips WHERE id = 'trip-before-corruption'"
            ).fetchone()
        )
        connection.execute("DROP TABLE trip_events")

    claimed = get_migration_status(database_path)
    assert claimed.current_version == claimed.latest_version == 4
    assert claimed.applied_versions == (1, 2, 3, 4)

    with pytest.raises(MigrationError, match="required core tables"):
        migrate_database(database_path, require_temporary=True)

    with existing_database_connection(database_path) as connection:
        history_after = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name, applied_at
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        trip_after = tuple(
            connection.execute(
                "SELECT * FROM trips WHERE id = 'trip-before-corruption'"
            ).fetchone()
        )
        trip_events_exists = connection.execute(
            """
            SELECT 1
            FROM sqlite_master
            WHERE type = 'table' AND name = 'trip_events'
            """
        ).fetchone()

    assert history_after == history_before
    assert trip_after == trip_before
    assert trip_events_exists is None


def test_failed_initial_migration_does_not_record_its_version(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "migrations"
    migrations_dir.mkdir()
    (migrations_dir / "0001_core_schema.sql").write_text(
        """
        CREATE TABLE partial_table (id INTEGER PRIMARY KEY);
        THIS IS NOT VALID SQL;
        """,
        encoding="utf-8",
    )

    with pytest.raises(MigrationError) as caught:
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    with existing_database_connection(database_path) as connection:
        versions = connection.execute(
            "SELECT version FROM schema_migrations"
        ).fetchall()
        partial_table = connection.execute(
            """
            SELECT 1
            FROM sqlite_master
            WHERE type = 'table' AND name = 'partial_table'
            """
        ).fetchone()

    assert versions == []
    assert partial_table is None
    assert str(database_path) not in str(caught.value)
    assert "CREATE TABLE" not in str(caught.value)


def test_failed_migration_rolls_back_its_schema_and_version(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "migrations"
    migrations_dir.mkdir()
    shutil.copyfile(
        DEFAULT_MIGRATIONS_DIR / "0001_core_schema.sql",
        migrations_dir / "0001_core_schema.sql",
    )
    (migrations_dir / "0002_broken.sql").write_text(
        """
        CREATE TABLE partial_table (id INTEGER PRIMARY KEY);
        THIS IS NOT VALID SQL;
        """,
        encoding="utf-8",
    )

    with pytest.raises(MigrationError, match="0002"):
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    assert "partial_table" not in _table_names(database_path)
    status = get_migration_status(
        database_path,
        migrations_dir=migrations_dir,
    )
    assert status.current_version == 1
    assert status.latest_version == 2
    assert status.applied_versions == (1,)


def test_application_startup_fails_when_migration_set_is_missing(
    test_settings: Settings,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    missing_migrations = tmp_path / "missing-migrations"

    def migrate_with_missing_set(
        database_path: str | Path,
        *,
        busy_timeout_ms: int,
        require_temporary: bool,
    ) -> MigrationStatus:
        return migrate_database(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
            migrations_dir=missing_migrations,
            require_temporary=require_temporary,
        )

    monkeypatch.setattr(
        main_module,
        "migrate_database",
        migrate_with_missing_set,
    )

    with (
        pytest.raises(MigrationError) as caught,
        TestClient(create_app(test_settings)) as client,
    ):
        client.get("/api/health")

    assert not test_settings.database_path.exists()
    assert str(missing_migrations) not in str(caught.value)
    assert "SELECT" not in str(caught.value)
