from __future__ import annotations

import hashlib
import shutil
import sqlite3
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.db.connection import existing_database_connection
from app.db.migrations import (
    DEFAULT_MIGRATIONS_DIR,
    MigrationError,
    migrate_database,
)
from app.main import create_app

CORE_MIGRATION = DEFAULT_MIGRATIONS_DIR / "0001_core_schema.sql"
PLACE_PROVIDER_MIGRATION = (
    DEFAULT_MIGRATIONS_DIR / "0002_place_provider_metadata.sql"
)
TRIP_EVENT_MIGRATION = DEFAULT_MIGRATIONS_DIR / "0003_trip_events.sql"

CORE_MIGRATION_SHA256 = (
    "845bbc2466ea4746162c914ecb1b8ecd9f56eed1e0732b76f2df4c3496556c6e"
)
PLACE_PROVIDER_MIGRATION_SHA256 = (
    "e25640c82b80a619f20e3192e4ce894072b376821eef27b95bb824df8bba75c2"
)
TRIP_EVENT_MIGRATION_SHA256 = (
    "9c98617157ce0f0c24f3251249eaedd4c88d3fd24acc85a11d5e249ac4db8c57"
)

TRIP_ID = "10000000-0000-4000-8000-000000000001"
DAY_ID = "20000000-0000-4000-8000-000000000001"
PRIMARY_PLACE_ID = "30000000-0000-4000-8000-000000000001"
ORIGIN_PLACE_ID = "30000000-0000-4000-8000-000000000002"
DESTINATION_PLACE_ID = "30000000-0000-4000-8000-000000000003"
ITEM_ID = "40000000-0000-4000-8000-000000000001"
NEW_ITEM_ID = "40000000-0000-4000-8000-000000000002"
EVENT_ID = "50000000-0000-4000-8000-000000000001"
VALID_FINGERPRINT = "a" * 64

FROZEN_CATEGORY_SUBTYPE_MATRIX = {
    "transport": ("flight", "train", "ferry"),
    "lodging": ("lodging",),
    "activity": ("attraction", "check_in_spot", "experience"),
    "dining": ("breakfast", "lunch", "dinner", "cafe", "other_dining"),
    "other": ("other",),
}
FROZEN_CATEGORIES = tuple(FROZEN_CATEGORY_SUBTYPE_MATRIX)
FROZEN_SUBTYPES = tuple(
    subtype
    for subtypes in FROZEN_CATEGORY_SUBTYPE_MATRIX.values()
    for subtype in subtypes
)
VALID_CATEGORY_SUBTYPE_PAIRS = tuple(
    (category, subtype)
    for category, subtypes in FROZEN_CATEGORY_SUBTYPE_MATRIX.items()
    for subtype in subtypes
)
INVALID_CATEGORY_SUBTYPE_PAIRS = tuple(
    (category, subtype)
    for category in FROZEN_CATEGORIES
    for subtype in FROZEN_SUBTYPES
    if subtype not in FROZEN_CATEGORY_SUBTYPE_MATRIX[category]
)

EVENT_INSERT_COLUMNS = (
    "id",
    "trip_id",
    "category",
    "subtype",
    "title",
    "details_json",
    "create_fingerprint",
    "create_fingerprint_version",
)

EXPECTED_EVENT_COLUMNS = (
    ("id", "TEXT", 1, None, 1),
    ("trip_id", "TEXT", 1, None, 0),
    ("category", "TEXT", 1, None, 0),
    ("subtype", "TEXT", 1, None, 0),
    ("title", "TEXT", 1, None, 0),
    ("notes", "TEXT", 0, None, 0),
    ("price_amount", "TEXT", 0, None, 0),
    ("currency", "TEXT", 0, None, 0),
    ("primary_place_id", "TEXT", 0, None, 0),
    ("origin_place_id", "TEXT", 0, None, 0),
    ("destination_place_id", "TEXT", 0, None, 0),
    ("details_json", "TEXT", 1, None, 0),
    ("details_schema_version", "INTEGER", 1, "1", 0),
    ("version", "INTEGER", 1, "1", 0),
    ("create_fingerprint", "TEXT", 1, None, 0),
    ("create_fingerprint_version", "INTEGER", 1, None, 0),
    (
        "created_at",
        "TEXT",
        1,
        "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')",
        0,
    ),
    (
        "updated_at",
        "TEXT",
        1,
        "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')",
        0,
    ),
)


def _prepare_0002_database(database_path: Path, tmp_path: Path) -> Path:
    migrations_dir = tmp_path / "migrations"
    migrations_dir.mkdir()
    shutil.copyfile(CORE_MIGRATION, migrations_dir / CORE_MIGRATION.name)
    shutil.copyfile(
        PLACE_PROVIDER_MIGRATION,
        migrations_dir / PLACE_PROVIDER_MIGRATION.name,
    )
    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert status.current_version == status.latest_version == 2
    assert status.applied_versions == (1, 2)
    return migrations_dir


def _upgrade_to_0003(database_path: Path, migrations_dir: Path) -> None:
    shutil.copyfile(
        TRIP_EVENT_MIGRATION,
        migrations_dir / TRIP_EVENT_MIGRATION.name,
    )
    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert status.current_version == status.latest_version == 3
    assert status.applied_versions == (1, 2, 3)


@pytest.fixture
def migrated_database(database_path: Path, tmp_path: Path) -> Path:
    migrations_dir = tmp_path / "historical-0003-migrations"
    migrations_dir.mkdir()
    for migration in (
        CORE_MIGRATION,
        PLACE_PROVIDER_MIGRATION,
        TRIP_EVENT_MIGRATION,
    ):
        shutil.copyfile(migration, migrations_dir / migration.name)
    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert status.current_version == status.latest_version == 3
    assert status.applied_versions == (1, 2, 3)
    return database_path


def _insert_trip_day_places_and_item(connection: sqlite3.Connection) -> None:
    connection.execute(
        """
        INSERT INTO trips (
            id, name, summary, start_date, end_date, timezone
        )
        VALUES (
            ?, 'TripEvent migration trip', 'Legacy trip summary',
            '2026-08-01', '2026-08-02', 'Asia/Shanghai'
        )
        """,
        (TRIP_ID,),
    )
    connection.execute(
        """
        INSERT INTO days (
            id, trip_id, date, title, summary, position, order_version
        )
        VALUES (
            ?, ?, '2026-08-01', 'Legacy day', 'Legacy day summary', 0, 7
        )
        """,
        (DAY_ID, TRIP_ID),
    )
    places = (
        (PRIMARY_PLACE_ID, "Primary place", "manual", None),
        (ORIGIN_PLACE_ID, "Origin place", "amap", "POI-ORIGIN"),
        (
            DESTINATION_PLACE_ID,
            "Destination place",
            "amap",
            "POI-DESTINATION",
        ),
    )
    for place_id, name, provider, source_ref in places:
        connection.execute(
            """
            INSERT INTO places (
                id,
                name,
                type,
                address,
                longitude,
                latitude,
                amap_poi_id,
                navigation_note,
                description,
                needs_location_review,
                source_provider,
                source_ref,
                coordinate_system
            )
            VALUES (
                ?, ?, 'fixture_type', ?, 102.7, 25.04, ?,
                'Navigation note', 'Place description', 0, ?, ?, 'gcj02'
            )
            """,
            (
                place_id,
                name,
                f"Address for {name}",
                source_ref,
                provider,
                source_ref,
            ),
        )
    connection.execute(
        """
        INSERT INTO itinerary_items (
            id,
            day_id,
            place_id,
            title,
            item_type,
            position,
            planned_start,
            planned_end,
            duration_minutes,
            time_mode,
            priority,
            status,
            description,
            user_note
        )
        VALUES (
            ?, ?, ?, 'Legacy item', 'place', 0,
            '09:00:00', '10:00:00', 60,
            'fixed', 'core', 'planned', 'Description', 'User note'
        )
        """,
        (ITEM_ID, DAY_ID, PRIMARY_PLACE_ID),
    )


def _legacy_snapshot(
    connection: sqlite3.Connection,
) -> dict[str, list[tuple[object, ...]]]:
    return {
        table: [
            tuple(row)
            for row in connection.execute(
                f"SELECT * FROM {table} ORDER BY id"
            ).fetchall()
        ]
        for table in ("trips", "days", "places", "itinerary_items")
    }


def _event_values(**overrides: object) -> dict[str, object]:
    values: dict[str, object] = {
        "id": EVENT_ID,
        "trip_id": TRIP_ID,
        "category": "other",
        "subtype": "other",
        "title": "Canonical event",
        "details_json": '{"kind":"other","date":"2026-08-01"}',
        "create_fingerprint": VALID_FINGERPRINT,
        "create_fingerprint_version": 1,
    }
    values.update(overrides)
    return values


def _insert_event(
    connection: sqlite3.Connection,
    **overrides: object,
) -> None:
    values = _event_values(**overrides)
    columns = tuple(values)
    placeholders = ", ".join("?" for _ in columns)
    connection.execute(
        f"INSERT INTO trip_events ({', '.join(columns)}) "
        f"VALUES ({placeholders})",
        tuple(values[column] for column in columns),
    )


def _schema_snapshot(connection: sqlite3.Connection) -> dict[str, object]:
    return {
        "history": [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name, applied_at
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ],
        "table_info": [
            tuple(row)
            for row in connection.execute(
                "PRAGMA table_info(trip_events)"
            ).fetchall()
        ],
        "foreign_keys": [
            tuple(row)
            for row in connection.execute(
                "PRAGMA foreign_key_list(trip_events)"
            ).fetchall()
        ],
        "indexes": [
            tuple(row)
            for row in connection.execute(
                "PRAGMA index_list(trip_events)"
            ).fetchall()
        ],
        "master": [
            tuple(row)
            for row in connection.execute(
                """
                SELECT type, name, tbl_name, sql
                FROM sqlite_master
                WHERE tbl_name = 'trip_events'
                ORDER BY type, name
                """
            ).fetchall()
        ],
    }


def test_immutable_migration_checksums_are_unchanged() -> None:
    assert hashlib.sha256(CORE_MIGRATION.read_bytes()).hexdigest() == (
        CORE_MIGRATION_SHA256
    )
    assert hashlib.sha256(PLACE_PROVIDER_MIGRATION.read_bytes()).hexdigest() == (
        PLACE_PROVIDER_MIGRATION_SHA256
    )
    assert hashlib.sha256(TRIP_EVENT_MIGRATION.read_bytes()).hexdigest() == (
        TRIP_EVENT_MIGRATION_SHA256
    )


def test_fresh_database_applies_0001_through_0003(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "fresh-0003-migrations"
    migrations_dir.mkdir()
    for migration in (
        CORE_MIGRATION,
        PLACE_PROVIDER_MIGRATION,
        TRIP_EVENT_MIGRATION,
    ):
        shutil.copyfile(migration, migrations_dir / migration.name)
    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )

    with existing_database_connection(database_path) as connection:
        history = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        event_count = connection.execute(
            "SELECT count(*) FROM trip_events"
        ).fetchone()[0]

    assert status.current_version == status.latest_version == 3
    assert status.applied_versions == (1, 2, 3)
    assert history == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
        (3, "trip_events"),
    ]
    assert event_count == 0


def test_populated_0002_upgrade_preserves_every_legacy_row(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0002_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_trip_day_places_and_item(connection)
        before = _legacy_snapshot(connection)

    _upgrade_to_0003(database_path, migrations_dir)

    with existing_database_connection(database_path) as connection:
        after = _legacy_snapshot(connection)
        event_count = connection.execute(
            "SELECT count(*) FROM trip_events"
        ).fetchone()[0]
        foreign_key_violations = connection.execute(
            "PRAGMA foreign_key_check"
        ).fetchall()

    assert after == before
    assert event_count == 0
    assert foreign_key_violations == []


def test_trip_events_exact_schema_is_frozen(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        columns = tuple(
            (
                str(row["name"]),
                str(row["type"]),
                int(row["notnull"]),
                row["dflt_value"],
                int(row["pk"]),
            )
            for row in connection.execute(
                "PRAGMA table_info(trip_events)"
            ).fetchall()
        )
        foreign_keys = {
            (
                str(row["from"]),
                str(row["table"]),
                str(row["to"]),
                str(row["on_update"]),
                str(row["on_delete"]),
                str(row["match"]),
            )
            for row in connection.execute(
                "PRAGMA foreign_key_list(trip_events)"
            ).fetchall()
        }
        indexes = {
            str(row["name"]): (
                int(row["unique"]),
                str(row["origin"]),
                int(row["partial"]),
            )
            for row in connection.execute(
                "PRAGMA index_list(trip_events)"
            ).fetchall()
        }
        index_sql = {
            str(row["name"]): str(row["sql"])
            for row in connection.execute(
                """
                SELECT name, sql
                FROM sqlite_master
                WHERE type = 'index'
                  AND tbl_name = 'trip_events'
                  AND sql IS NOT NULL
                ORDER BY name
                """
            ).fetchall()
        }
        table_row = connection.execute(
            """
            SELECT sql
            FROM sqlite_master
            WHERE type = 'table' AND name = 'trip_events'
            """
        ).fetchone()
        triggers = connection.execute(
            """
            SELECT name
            FROM sqlite_master
            WHERE type = 'trigger' AND tbl_name = 'trip_events'
            """
        ).fetchall()

    assert columns == EXPECTED_EVENT_COLUMNS
    assert foreign_keys == {
        ("trip_id", "trips", "id", "NO ACTION", "CASCADE", "NONE"),
        (
            "primary_place_id",
            "places",
            "id",
            "NO ACTION",
            "RESTRICT",
            "NONE",
        ),
        (
            "origin_place_id",
            "places",
            "id",
            "NO ACTION",
            "RESTRICT",
            "NONE",
        ),
        (
            "destination_place_id",
            "places",
            "id",
            "NO ACTION",
            "RESTRICT",
            "NONE",
        ),
    }
    assert indexes == {
        "sqlite_autoindex_trip_events_1": (1, "pk", 0),
        "index_trip_events_trip_id": (0, "c", 0),
        "index_trip_events_primary_place_id": (0, "c", 0),
        "index_trip_events_origin_place_id": (0, "c", 0),
        "index_trip_events_destination_place_id": (0, "c", 0),
    }
    assert index_sql == {
        "index_trip_events_destination_place_id": (
            "CREATE INDEX index_trip_events_destination_place_id\n"
            "    ON trip_events (destination_place_id)"
        ),
        "index_trip_events_origin_place_id": (
            "CREATE INDEX index_trip_events_origin_place_id\n"
            "    ON trip_events (origin_place_id)"
        ),
        "index_trip_events_primary_place_id": (
            "CREATE INDEX index_trip_events_primary_place_id\n"
            "    ON trip_events (primary_place_id)"
        ),
        "index_trip_events_trip_id": (
            "CREATE INDEX index_trip_events_trip_id\n"
            "    ON trip_events (trip_id)"
        ),
    }
    assert table_row is not None
    table_sql = str(table_row["sql"])
    assert "json_valid(details_json)" in table_sql
    assert "json_extract(details_json, '$.kind') = subtype" in table_sql
    assert "category = 'transport' AND subtype IN" in table_sql
    assert "category = 'other' AND subtype = 'other'" in table_sql
    assert "create_fingerprint_version >= 1" in table_sql
    assert "created_at <= updated_at" in table_sql
    assert "event_id" not in table_sql
    assert "event_role" not in table_sql
    assert triggers == []


@pytest.mark.parametrize(
    "missing_column",
    EVENT_INSERT_COLUMNS,
)
def test_required_event_columns_cannot_be_omitted(
    migrated_database: Path,
    missing_column: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Required fields trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        values = _event_values()
        columns = tuple(
            column for column in EVENT_INSERT_COLUMNS if column != missing_column
        )
        placeholders = ", ".join("?" for _ in columns)
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                f"INSERT INTO trip_events ({', '.join(columns)}) "
                f"VALUES ({placeholders})",
                tuple(values[column] for column in columns),
            )


@pytest.mark.parametrize(
    ("category", "subtype"),
    VALID_CATEGORY_SUBTYPE_PAIRS,
)
def test_every_frozen_category_subtype_pair_is_accepted(
    migrated_database: Path,
    category: str,
    subtype: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Category trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        _insert_event(
            connection,
            category=category,
            subtype=subtype,
            details_json=f'{{"kind":"{subtype}"}}',
        )


@pytest.mark.parametrize(
    ("category", "subtype"),
    INVALID_CATEGORY_SUBTYPE_PAIRS,
)
def test_every_cross_category_subtype_pair_is_rejected(
    migrated_database: Path,
    category: str,
    subtype: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Subtype trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(
                connection,
                category=category,
                subtype=subtype,
                details_json=f'{{"kind":"{subtype}"}}',
            )


@pytest.mark.parametrize(
    ("field", "invalid_value"),
    (
        ("category", "transportation"),
        ("category", b"transport"),
        ("subtype", "hotel"),
        ("subtype", b"other"),
        ("title", "   "),
        ("id", "   "),
    ),
)
def test_invalid_core_domain_values_are_rejected(
    migrated_database: Path,
    field: str,
    invalid_value: object,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Invalid core trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(connection, **{field: invalid_value})


@pytest.mark.parametrize(
    "details_json",
    (
        "not-json",
        "[]",
        "{}",
        '{"kind":null}',
        '{"kind":"activity"}',
    ),
)
def test_details_json_must_be_an_object_with_matching_kind(
    migrated_database: Path,
    details_json: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Details trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(connection, details_json=details_json)


@pytest.mark.parametrize("schema_version", (1, 2, 4, 99))
def test_positive_details_schema_versions_are_accepted(
    migrated_database: Path,
    schema_version: int,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Details version trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        _insert_event(
            connection,
            details_schema_version=schema_version,
        )


@pytest.mark.parametrize("schema_version", (0, -1, 1.5, b"1"))
def test_invalid_details_schema_versions_are_rejected(
    migrated_database: Path,
    schema_version: object,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Bad details version trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(
                connection,
                details_schema_version=schema_version,
            )


@pytest.mark.parametrize("fingerprint_version", (1, 2, 3, 4, 99))
def test_future_positive_fingerprint_versions_are_accepted(
    migrated_database: Path,
    fingerprint_version: int,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Fingerprint trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        _insert_event(
            connection,
            create_fingerprint_version=fingerprint_version,
        )
        stored = connection.execute(
            """
            SELECT create_fingerprint, create_fingerprint_version
            FROM trip_events
            WHERE id = ?
            """,
            (EVENT_ID,),
        ).fetchone()

    assert stored is not None
    assert tuple(stored) == (VALID_FINGERPRINT, fingerprint_version)


@pytest.mark.parametrize(
    "fingerprint",
    (
        "a" * 63,
        "a" * 65,
        "A" * 64,
        "g" * 64,
        b"a" * 64,
        1,
    ),
)
def test_invalid_fingerprint_physical_representations_are_rejected(
    migrated_database: Path,
    fingerprint: object,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Bad fingerprint trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(connection, create_fingerprint=fingerprint)


@pytest.mark.parametrize("fingerprint_version", (0, -1, 1.5, b"1"))
def test_invalid_fingerprint_versions_are_rejected(
    migrated_database: Path,
    fingerprint_version: object,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Bad fingerprint version trip', '2026-08-01',
                    '2026-08-01', 'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(
                connection,
                create_fingerprint_version=fingerprint_version,
            )


def test_event_version_and_details_version_default_to_one(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Version defaults trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        _insert_event(connection)
        row = connection.execute(
            """
            SELECT version, details_schema_version
            FROM trip_events
            WHERE id = ?
            """,
            (EVENT_ID,),
        ).fetchone()

    assert row is not None
    assert tuple(row) == (1, 1)


@pytest.mark.parametrize("event_version", (0, -1, 1.5, b"1"))
def test_nonpositive_or_noninteger_event_versions_are_rejected(
    migrated_database: Path,
    event_version: object,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Bad Event version trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(connection, version=event_version)


@pytest.mark.parametrize("event_version", (1, 2, 17))
def test_positive_event_versions_are_accepted(
    migrated_database: Path,
    event_version: int,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Event version trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        _insert_event(connection, version=event_version)


@pytest.mark.parametrize("price_amount", ("0", "12", "12.50", "000.10"))
def test_nonnegative_decimal_text_and_currency_pair_are_accepted(
    migrated_database: Path,
    price_amount: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Price trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        _insert_event(
            connection,
            price_amount=price_amount,
            currency="CNY",
        )


@pytest.mark.parametrize(
    ("price_amount", "currency"),
    (
        ("1", None),
        (None, "CNY"),
        ("-1", "CNY"),
        ("1.2.3", "CNY"),
        (".1", "CNY"),
        ("1.", "CNY"),
        ("", "CNY"),
        (b"1", "CNY"),
        (b"1.5", "CNY"),
        ("1", "   "),
    ),
)
def test_invalid_price_or_currency_storage_is_rejected(
    migrated_database: Path,
    price_amount: object,
    currency: object,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Bad price trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(
                connection,
                price_amount=price_amount,
                currency=currency,
            )


@pytest.mark.parametrize(
    ("created_at", "updated_at"),
    (
        ("2026-08-01T12:00:00", "2026-08-01T12:00:00.000Z"),
        ("2026-08-01T24:00:00.000Z", "2026-08-01T24:00:00.000Z"),
        ("2026-08-01T12:00:00.001Z", "2026-08-01T12:00:00.000Z"),
    ),
)
def test_event_timestamps_use_existing_canonical_utc_rules(
    migrated_database: Path,
    created_at: str,
    updated_at: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Timestamp trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(
                connection,
                created_at=created_at,
                updated_at=updated_at,
            )


@pytest.mark.parametrize(
    "place_column",
    ("primary_place_id", "origin_place_id", "destination_place_id"),
)
def test_trip_and_place_foreign_keys_reject_missing_parents(
    migrated_database: Path,
    place_column: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'FK trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(
                connection,
                **{place_column: "missing-place"},
            )

        with pytest.raises(sqlite3.IntegrityError):
            _insert_event(
                connection,
                id="50000000-0000-4000-8000-000000000002",
                trip_id="missing-trip",
            )


def test_referenced_place_delete_is_restricted(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (id, name, start_date, end_date, timezone)
            VALUES (?, 'Place delete trip', '2026-08-01', '2026-08-01',
                    'Asia/Shanghai')
            """,
            (TRIP_ID,),
        )
        connection.execute(
            """
            INSERT INTO places (id, name, type)
            VALUES (?, 'Referenced place', 'place')
            """,
            (PRIMARY_PLACE_ID,),
        )
        _insert_event(connection, primary_place_id=PRIMARY_PLACE_ID)

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                "DELETE FROM places WHERE id = ?",
                (PRIMARY_PLACE_ID,),
            )

        assert connection.execute(
            "SELECT count(*) FROM trip_events"
        ).fetchone()[0] == 1
        assert connection.execute(
            "SELECT count(*) FROM places"
        ).fetchone()[0] == 1


def test_trip_delete_cascades_event_but_preserves_places(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip_day_places_and_item(connection)
        _insert_event(
            connection,
            primary_place_id=PRIMARY_PLACE_ID,
            origin_place_id=ORIGIN_PLACE_ID,
            destination_place_id=DESTINATION_PLACE_ID,
        )

        connection.execute("DELETE FROM trips WHERE id = ?", (TRIP_ID,))

        assert connection.execute(
            "SELECT count(*) FROM trip_events"
        ).fetchone()[0] == 0
        assert connection.execute(
            "SELECT count(*) FROM days"
        ).fetchone()[0] == 0
        assert connection.execute(
            "SELECT count(*) FROM itinerary_items"
        ).fetchone()[0] == 0
        assert connection.execute(
            "SELECT count(*) FROM places"
        ).fetchone()[0] == 3


def test_reopen_keeps_0003_history_and_schema_stable(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = tmp_path / "reopen-0003-migrations"
    migrations_dir.mkdir()
    for migration in (
        CORE_MIGRATION,
        PLACE_PROVIDER_MIGRATION,
        TRIP_EVENT_MIGRATION,
    ):
        shutil.copyfile(migration, migrations_dir / migration.name)
    first = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    with existing_database_connection(database_path) as connection:
        before = _schema_snapshot(connection)

    second = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    with existing_database_connection(database_path) as connection:
        after = _schema_snapshot(connection)

    assert first.applied_versions == second.applied_versions == (1, 2, 3)
    assert after == before


def test_failed_0003_rolls_back_schema_history_and_can_retry(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0002_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_trip_day_places_and_item(connection)
        legacy_before = _legacy_snapshot(connection)

    production_sql = TRIP_EVENT_MIGRATION.read_text(encoding="utf-8")
    marker = "CREATE INDEX index_trip_events_destination_place_id"
    assert production_sql.count(marker) == 1
    broken_path = migrations_dir / TRIP_EVENT_MIGRATION.name
    broken_path.write_text(
        production_sql.replace(marker, f"THIS IS NOT VALID SQL;\n\n{marker}"),
        encoding="utf-8",
    )

    with pytest.raises(MigrationError, match="0003"):
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    with existing_database_connection(database_path) as connection:
        history_after_failure = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        event_objects = connection.execute(
            """
            SELECT type, name
            FROM sqlite_master
            WHERE tbl_name = 'trip_events'
            """
        ).fetchall()
        legacy_after_failure = _legacy_snapshot(connection)

    assert history_after_failure == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
    ]
    assert event_objects == []
    assert legacy_after_failure == legacy_before

    shutil.copyfile(TRIP_EVENT_MIGRATION, broken_path)
    retried = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert retried.applied_versions == (1, 2, 3)

    with existing_database_connection(database_path) as connection:
        assert _legacy_snapshot(connection) == legacy_before
        assert connection.execute(
            "SELECT count(*) FROM trip_events"
        ).fetchone()[0] == 0


def test_current_m2_api_and_persistence_are_unchanged_at_version_3(
    database_path: Path,
    tmp_path: Path,
    test_settings: Settings,
) -> None:
    migrations_dir = _prepare_0002_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_trip_day_places_and_item(connection)
    _upgrade_to_0003(database_path, migrations_dir)

    with TestClient(create_app(test_settings)) as client:
        current_trip = client.get("/api/trips/current")
        days = client.get(f"/api/trips/{TRIP_ID}/days")
        place = client.get(f"/api/places/{PRIMARY_PLACE_ID}")
        itinerary = client.get(f"/api/days/{DAY_ID}/itinerary")
        detail = client.get(f"/api/itinerary-items/{ITEM_ID}")
        created = client.post(
            f"/api/days/{DAY_ID}/itinerary-items",
            json={
                "id": NEW_ITEM_ID,
                "place_id": PRIMARY_PLACE_ID,
                "title": "Created after 0003",
                "item_type": "place",
            },
        )
        updated = client.patch(
            f"/api/days/{DAY_ID}/itinerary-items/{NEW_ITEM_ID}",
            json={"title": "Updated after 0003"},
        )
        deleted = client.delete(
            f"/api/days/{DAY_ID}/itinerary-items/{NEW_ITEM_ID}"
        )
        openapi = client.get("/api/openapi.json")

    assert current_trip.status_code == 200
    assert days.status_code == 200
    assert place.status_code == 200
    assert itinerary.status_code == 200
    assert detail.status_code == 200
    assert created.status_code == 201
    assert updated.status_code == 200
    assert deleted.status_code == 200
    assert updated.json()["item"]["title"] == "Updated after 0003"
    assert deleted.json()["item"] is None
    assert "trip_event" not in str(place.json()).casefold()
    assert "trip_event" not in str(itinerary.json()).casefold()
    assert "trip_event" not in str(detail.json()).casefold()
    assert all(
        "event_id" not in item and "event_role" not in item
        for item in itinerary.json()["items"]
    )
    openapi_document = openapi.json()
    assert not any("event" in path for path in openapi_document["paths"])
    assert not any(
        "tripevent" in schema_name.casefold()
        for schema_name in openapi_document["components"]["schemas"]
    )

    with TestClient(create_app(test_settings)) as restarted_client:
        after_restart = restarted_client.get(
            f"/api/days/{DAY_ID}/itinerary"
        )
        place_after_restart = restarted_client.get(
            f"/api/places/{PRIMARY_PLACE_ID}"
        )

    assert after_restart.status_code == 200
    assert [
        item["id"] for item in after_restart.json()["items"]
    ] == [ITEM_ID]
    assert place_after_restart.status_code == 200

    with existing_database_connection(database_path) as connection:
        assert connection.execute(
            "SELECT count(*) FROM trip_events"
        ).fetchone()[0] == 0
