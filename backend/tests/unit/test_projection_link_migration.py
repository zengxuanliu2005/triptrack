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
PROJECTION_LINK_MIGRATION = (
    DEFAULT_MIGRATIONS_DIR / "0004_projection_links.sql"
)

CORE_MIGRATION_SHA256 = (
    "845bbc2466ea4746162c914ecb1b8ecd9f56eed1e0732b76f2df4c3496556c6e"
)
PLACE_PROVIDER_MIGRATION_SHA256 = (
    "e25640c82b80a619f20e3192e4ce894072b376821eef27b95bb824df8bba75c2"
)
TRIP_EVENT_MIGRATION_SHA256 = (
    "9c98617157ce0f0c24f3251249eaedd4c88d3fd24acc85a11d5e249ac4db8c57"
)
PROJECTION_LINK_MIGRATION_SHA256 = (
    "c9e06d5c8fc936ebed9483ec825c17229cfcb08625cdf2d420f49b30f8af2a36"
)

TRIP_A = "10000000-0000-4000-8000-000000000001"
TRIP_B = "10000000-0000-4000-8000-000000000002"
DAY_A = "20000000-0000-4000-8000-000000000001"
DAY_A_2 = "20000000-0000-4000-8000-000000000002"
DAY_B = "20000000-0000-4000-8000-000000000003"
PLACE_ID = "30000000-0000-4000-8000-000000000001"
LEGACY_ITEM_ID = "40000000-0000-4000-8000-000000000001"
NEW_LEGACY_ITEM_ID = "40000000-0000-4000-8000-000000000002"
VALID_FINGERPRINT = "a" * 64

ROLE_CATEGORY_MATRIX = {
    "transport": {"single", "departure", "arrival"},
    "lodging": {"check_in", "check_out"},
    "activity": {"single"},
    "dining": {"single"},
    "other": {"single"},
}
ALL_ROLES = ("single", "departure", "arrival", "check_in", "check_out")

REQUIRED_SCHEMA_OBJECTS = {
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

LEGACY_ITEM_COLUMNS = (
    "id",
    "day_id",
    "place_id",
    "title",
    "item_type",
    "position",
    "planned_start",
    "planned_end",
    "duration_minutes",
    "time_mode",
    "priority",
    "status",
    "description",
    "user_note",
    "rating",
    "skip_reason",
    "actual_duration_minutes",
    "created_at",
    "updated_at",
)

EXPECTED_ITEM_COLUMNS = (
    ("id", "TEXT", 0, None, 1),
    ("day_id", "TEXT", 1, None, 0),
    ("place_id", "TEXT", 0, None, 0),
    ("title", "TEXT", 1, None, 0),
    ("item_type", "TEXT", 1, None, 0),
    ("position", "INTEGER", 1, None, 0),
    ("planned_start", "TEXT", 0, None, 0),
    ("planned_end", "TEXT", 0, None, 0),
    ("duration_minutes", "INTEGER", 0, None, 0),
    ("time_mode", "TEXT", 1, "'flexible'", 0),
    ("priority", "TEXT", 1, "'core'", 0),
    ("status", "TEXT", 1, "'planned'", 0),
    ("description", "TEXT", 0, None, 0),
    ("user_note", "TEXT", 0, None, 0),
    ("rating", "INTEGER", 0, None, 0),
    ("skip_reason", "TEXT", 0, None, 0),
    ("actual_duration_minutes", "INTEGER", 0, None, 0),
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
    ("event_id", "TEXT", 0, None, 0),
    ("event_role", "TEXT", 0, None, 0),
)

ITEM_RESPONSE_FIELDS = {
    *LEGACY_ITEM_COLUMNS,
    "place",
}


def _copy_migrations(migrations_dir: Path, through: int) -> None:
    migrations_dir.mkdir()
    for migration in (
        CORE_MIGRATION,
        PLACE_PROVIDER_MIGRATION,
        TRIP_EVENT_MIGRATION,
        PROJECTION_LINK_MIGRATION,
    )[:through]:
        shutil.copyfile(migration, migrations_dir / migration.name)


def _prepare_0003_database(database_path: Path, tmp_path: Path) -> Path:
    migrations_dir = tmp_path / "migrations"
    _copy_migrations(migrations_dir, 3)
    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert status.current_version == status.latest_version == 3
    assert status.applied_versions == (1, 2, 3)
    return migrations_dir


def _upgrade_to_0004(database_path: Path, migrations_dir: Path) -> None:
    shutil.copyfile(
        PROJECTION_LINK_MIGRATION,
        migrations_dir / PROJECTION_LINK_MIGRATION.name,
    )
    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert status.current_version == status.latest_version == 4
    assert status.applied_versions == (1, 2, 3, 4)


def _insert_trip(
    connection: sqlite3.Connection,
    trip_id: str,
    *,
    name: str,
) -> None:
    connection.execute(
        """
        INSERT INTO trips (id, name, start_date, end_date, timezone)
        VALUES (?, ?, '2026-08-01', '2026-08-03', 'Asia/Shanghai')
        """,
        (trip_id, name),
    )


def _insert_day(
    connection: sqlite3.Connection,
    day_id: str,
    trip_id: str,
    date: str,
    position: int,
) -> None:
    connection.execute(
        """
        INSERT INTO days (id, trip_id, date, title, position)
        VALUES (?, ?, ?, ?, ?)
        """,
        (day_id, trip_id, date, f"Day {position}", position),
    )


def _insert_event(
    connection: sqlite3.Connection,
    event_id: str,
    *,
    trip_id: str = TRIP_A,
    category: str = "other",
) -> None:
    subtype = {
        "transport": "flight",
        "lodging": "lodging",
        "activity": "attraction",
        "dining": "lunch",
        "other": "other",
    }[category]
    connection.execute(
        """
        INSERT INTO trip_events (
            id, trip_id, category, subtype, title, details_json,
            create_fingerprint, create_fingerprint_version
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, 1)
        """,
        (
            event_id,
            trip_id,
            category,
            subtype,
            f"{category} event",
            f'{{"kind":"{subtype}"}}',
            VALID_FINGERPRINT,
        ),
    )


def _insert_item(
    connection: sqlite3.Connection,
    item_id: str,
    *,
    day_id: str = DAY_A,
    position: int = 0,
    event_id: str | None = None,
    event_role: object = None,
    place_id: str | None = None,
) -> None:
    connection.execute(
        """
        INSERT INTO itinerary_items (
            id, day_id, place_id, title, item_type, position,
            event_id, event_role
        )
        VALUES (?, ?, ?, ?, 'place', ?, ?, ?)
        """,
        (
            item_id,
            day_id,
            place_id,
            f"Item {item_id[-4:]}",
            position,
            event_id,
            event_role,
        ),
    )


def _insert_v3_legacy_item(
    connection: sqlite3.Connection,
    item_id: str,
    *,
    place_id: str | None = None,
) -> None:
    connection.execute(
        """
        INSERT INTO itinerary_items (
            id, day_id, place_id, title, item_type, position
        )
        VALUES (?, ?, ?, 'Legacy item', 'place', 0)
        """,
        (item_id, DAY_A, place_id),
    )


def _insert_base_fixture(connection: sqlite3.Connection) -> None:
    _insert_trip(connection, TRIP_A, name="Trip A")
    _insert_trip(connection, TRIP_B, name="Trip B")
    _insert_day(connection, DAY_A, TRIP_A, "2026-08-01", 0)
    _insert_day(connection, DAY_A_2, TRIP_A, "2026-08-02", 1)
    _insert_day(connection, DAY_B, TRIP_B, "2026-08-01", 0)
    connection.execute(
        """
        INSERT INTO places (id, name, type)
        VALUES (?, 'Preserved place', 'place')
        """,
        (PLACE_ID,),
    )


def _event_id(number: int) -> str:
    return f"50000000-0000-4000-8000-{number:012d}"


def _item_id(number: int) -> str:
    return f"40000000-0000-4000-8000-{number:012d}"


def _legacy_snapshot(
    connection: sqlite3.Connection,
) -> list[tuple[object, ...]]:
    columns = ", ".join(LEGACY_ITEM_COLUMNS)
    return [
        tuple(row)
        for row in connection.execute(
            f"SELECT {columns} FROM itinerary_items ORDER BY id"
        ).fetchall()
    ]


def _projection_schema_snapshot(
    connection: sqlite3.Connection,
) -> dict[str, list[tuple[object, ...]]]:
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
        "columns": [
            tuple(row)
            for row in connection.execute(
                "PRAGMA table_info(itinerary_items)"
            ).fetchall()
        ],
        "objects": [
            tuple(row)
            for row in connection.execute(
                """
                SELECT type, name, tbl_name, sql
                FROM sqlite_master
                WHERE name IN (
                    'index_itinerary_items_event_role_unique',
                    'trigger_itinerary_items_event_link_pair_insert',
                    'trigger_itinerary_items_event_link_pair_update',
                    'trigger_itinerary_items_event_trip_insert',
                    'trigger_itinerary_items_event_trip_update',
                    'trigger_days_event_trip_update',
                    'trigger_trip_events_projection_trip_update',
                    'trigger_itinerary_items_event_role_insert',
                    'trigger_itinerary_items_event_role_update',
                    'trigger_trip_events_projection_role_update'
                )
                ORDER BY type, name
                """
            ).fetchall()
        ],
    }


def test_immutable_migration_checksums_are_frozen() -> None:
    assert hashlib.sha256(CORE_MIGRATION.read_bytes()).hexdigest() == (
        CORE_MIGRATION_SHA256
    )
    assert hashlib.sha256(PLACE_PROVIDER_MIGRATION.read_bytes()).hexdigest() == (
        PLACE_PROVIDER_MIGRATION_SHA256
    )
    assert hashlib.sha256(TRIP_EVENT_MIGRATION.read_bytes()).hexdigest() == (
        TRIP_EVENT_MIGRATION_SHA256
    )
    assert hashlib.sha256(PROJECTION_LINK_MIGRATION.read_bytes()).hexdigest() == (
        PROJECTION_LINK_MIGRATION_SHA256
    )


def test_fresh_database_applies_0001_through_0004(database_path: Path) -> None:
    status = migrate_database(database_path, require_temporary=True)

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

    assert status.current_version == status.latest_version == 4
    assert status.applied_versions == (1, 2, 3, 4)
    assert history == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
        (3, "trip_events"),
        (4, "projection_links"),
    ]


def test_populated_0003_upgrade_preserves_legacy_and_event_rows(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0003_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_base_fixture(connection)
        _insert_v3_legacy_item(
            connection,
            LEGACY_ITEM_ID,
            place_id=PLACE_ID,
        )
        _insert_event(connection, _event_id(1), category="transport")
        legacy_before = _legacy_snapshot(connection)
        events_before = [
            tuple(row)
            for row in connection.execute(
                "SELECT * FROM trip_events ORDER BY id"
            ).fetchall()
        ]

    _upgrade_to_0004(database_path, migrations_dir)

    with existing_database_connection(database_path) as connection:
        legacy_after = _legacy_snapshot(connection)
        links = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT id, event_id, event_role
                FROM itinerary_items
                ORDER BY id
                """
            ).fetchall()
        ]
        events_after = [
            tuple(row)
            for row in connection.execute(
                "SELECT * FROM trip_events ORDER BY id"
            ).fetchall()
        ]
        foreign_key_violations = connection.execute(
            "PRAGMA foreign_key_check"
        ).fetchall()

    assert legacy_after == legacy_before
    assert links == [(LEGACY_ITEM_ID, None, None)]
    assert events_after == events_before
    assert foreign_key_violations == []


def test_itinerary_items_projection_schema_is_exact(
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
                "PRAGMA table_info(itinerary_items)"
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
                "PRAGMA foreign_key_list(itinerary_items)"
            ).fetchall()
        }
        indexes = {
            str(row["name"]): (
                int(row["unique"]),
                str(row["origin"]),
                int(row["partial"]),
            )
            for row in connection.execute(
                "PRAGMA index_list(itinerary_items)"
            ).fetchall()
        }
        objects = {
            str(row["name"]): str(row["type"])
            for row in connection.execute(
                """
                SELECT name, type
                FROM sqlite_master
                WHERE name IN (
                    'index_itinerary_items_event_role_unique',
                    'trigger_itinerary_items_event_link_pair_insert',
                    'trigger_itinerary_items_event_link_pair_update',
                    'trigger_itinerary_items_event_trip_insert',
                    'trigger_itinerary_items_event_trip_update',
                    'trigger_days_event_trip_update',
                    'trigger_trip_events_projection_trip_update',
                    'trigger_itinerary_items_event_role_insert',
                    'trigger_itinerary_items_event_role_update',
                    'trigger_trip_events_projection_role_update'
                )
                """
            ).fetchall()
        }
        index_sql_row = connection.execute(
            """
            SELECT sql
            FROM sqlite_master
            WHERE type = 'index'
              AND name = 'index_itinerary_items_event_role_unique'
            """
        ).fetchone()

    assert columns == EXPECTED_ITEM_COLUMNS
    assert foreign_keys == {
        ("day_id", "days", "id", "NO ACTION", "CASCADE", "NONE"),
        ("place_id", "places", "id", "NO ACTION", "RESTRICT", "NONE"),
        ("event_id", "trip_events", "id", "NO ACTION", "CASCADE", "NONE"),
    }
    assert indexes["index_itinerary_items_event_role_unique"] == (1, "c", 1)
    assert indexes["index_itinerary_items_place_id"] == (0, "c", 0)
    assert indexes["index_itinerary_items_stable_order"] == (0, "c", 0)
    assert objects == REQUIRED_SCHEMA_OBJECTS
    assert index_sql_row is not None
    assert "ON itinerary_items (event_id, event_role)" in str(
        index_sql_row["sql"]
    )
    assert "WHERE event_id IS NOT NULL" in str(index_sql_row["sql"])


def test_pair_null_invariant_covers_insert_and_update(
    migrated_database: Path,
) -> None:
    event_id = _event_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_id)
        _insert_item(connection, _item_id(1), position=0)
        _insert_item(
            connection,
            _item_id(2),
            position=1,
            event_id=event_id,
            event_role="single",
        )

        with pytest.raises(sqlite3.IntegrityError):
            _insert_item(
                connection,
                _item_id(3),
                position=2,
                event_role="single",
            )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_item(
                connection,
                _item_id(4),
                position=2,
                event_id=event_id,
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                "UPDATE itinerary_items SET event_role = 'single' WHERE id = ?",
                (_item_id(1),),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                "UPDATE itinerary_items SET event_id = NULL WHERE id = ?",
                (_item_id(2),),
            )

        connection.execute(
            """
            UPDATE itinerary_items
            SET event_id = NULL, event_role = NULL
            WHERE id = ?
            """,
            (_item_id(2),),
        )
        connection.execute(
            """
            UPDATE itinerary_items
            SET event_id = ?, event_role = 'single'
            WHERE id = ?
            """,
            (event_id, _item_id(1)),
        )

        rows = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT id, event_id, event_role
                FROM itinerary_items
                ORDER BY id
                """
            ).fetchall()
        ]

    assert rows == [
        (_item_id(1), event_id, "single"),
        (_item_id(2), None, None),
    ]


@pytest.mark.parametrize(
    ("role", "category"),
    (
        ("single", "other"),
        ("departure", "transport"),
        ("arrival", "transport"),
        ("check_in", "lodging"),
        ("check_out", "lodging"),
    ),
)
def test_every_frozen_role_is_accepted(
    migrated_database: Path,
    role: str,
    category: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        event_id = _event_id(1)
        _insert_event(connection, event_id, category=category)
        _insert_item(
            connection,
            _item_id(1),
            event_id=event_id,
            event_role=role,
        )


@pytest.mark.parametrize(
    "invalid_role",
    ("", " ", "unknown", "Single", "DEPARTURE", b"single"),
)
def test_invalid_role_physical_values_are_rejected(
    migrated_database: Path,
    invalid_role: object,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        event_id = _event_id(1)
        _insert_event(connection, event_id)
        with pytest.raises(sqlite3.IntegrityError):
            _insert_item(
                connection,
                _item_id(1),
                event_id=event_id,
                event_role=invalid_role,
            )


def test_event_foreign_key_rejects_missing_event(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        with pytest.raises(sqlite3.IntegrityError):
            _insert_item(
                connection,
                _item_id(1),
                event_id="missing-event",
                event_role="single",
            )


def test_event_role_uniqueness_is_scoped_to_each_event(
    migrated_database: Path,
) -> None:
    first_event = _event_id(1)
    second_event = _event_id(2)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, first_event, category="transport")
        _insert_event(connection, second_event, category="transport")
        _insert_item(
            connection,
            _item_id(1),
            position=0,
            event_id=first_event,
            event_role="departure",
        )
        _insert_item(
            connection,
            _item_id(2),
            position=1,
            event_id=first_event,
            event_role="arrival",
        )
        _insert_item(
            connection,
            _item_id(3),
            position=2,
            event_id=second_event,
            event_role="departure",
        )
        with pytest.raises(sqlite3.IntegrityError):
            _insert_item(
                connection,
                _item_id(4),
                position=3,
                event_id=first_event,
                event_role="departure",
            )


@pytest.mark.parametrize(
    ("category", "role"),
    tuple(
        (category, role)
        for category in ROLE_CATEGORY_MATRIX
        for role in ALL_ROLES
    ),
)
def test_role_category_compatibility_matrix(
    migrated_database: Path,
    category: str,
    role: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        event_id = _event_id(1)
        _insert_event(connection, event_id, category=category)
        if role in ROLE_CATEGORY_MATRIX[category]:
            _insert_item(
                connection,
                _item_id(1),
                event_id=event_id,
                event_role=role,
            )
        else:
            with pytest.raises(sqlite3.IntegrityError):
                _insert_item(
                    connection,
                    _item_id(1),
                    event_id=event_id,
                    event_role=role,
                )


def test_role_category_compatibility_covers_item_and_parent_updates(
    migrated_database: Path,
) -> None:
    transport_event = _event_id(1)
    lodging_event = _event_id(2)
    activity_event = _event_id(3)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, transport_event, category="transport")
        _insert_event(connection, lodging_event, category="lodging")
        _insert_event(connection, activity_event, category="activity")
        _insert_item(
            connection,
            _item_id(1),
            event_id=transport_event,
            event_role="departure",
        )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE itinerary_items
                SET event_id = ?, event_role = 'departure'
                WHERE id = ?
                """,
                (lodging_event, _item_id(1)),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE itinerary_items
                SET event_id = ?, event_role = 'arrival'
                WHERE id = ?
                """,
                (activity_event, _item_id(1)),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE trip_events
                SET category = 'lodging', subtype = 'lodging',
                    details_json = '{"kind":"lodging"}'
                WHERE id = ?
                """,
                (transport_event,),
            )


def test_role_category_simultaneous_event_and_role_reassignment_uses_final_state(
    migrated_database: Path,
) -> None:
    transport_event = _event_id(1)
    lodging_event = _event_id(2)
    item_id = _item_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, transport_event, category="transport")
        _insert_event(connection, lodging_event, category="lodging")
        _insert_item(
            connection,
            item_id,
            event_id=transport_event,
            event_role="departure",
        )

        connection.execute(
            """
            UPDATE itinerary_items
            SET event_id = ?, event_role = 'check_in'
            WHERE id = ?
            """,
            (lodging_event, item_id),
        )

        row = connection.execute(
            """
            SELECT event_id, event_role
            FROM itinerary_items
            WHERE id = ?
            """,
            (item_id,),
        ).fetchone()

    assert row is not None
    assert tuple(row) == (lodging_event, "check_in")


def test_role_category_simultaneous_event_and_role_reassignment_rejects_final_mismatch(
    migrated_database: Path,
) -> None:
    transport_event = _event_id(1)
    lodging_event = _event_id(2)
    item_id = _item_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, transport_event, category="transport")
        _insert_event(connection, lodging_event, category="lodging")
        _insert_item(
            connection,
            item_id,
            event_id=transport_event,
            event_role="arrival",
        )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE itinerary_items
                SET event_id = ?, event_role = 'departure'
                WHERE id = ?
                """,
                (lodging_event, item_id),
            )

        row = connection.execute(
            """
            SELECT event_id, event_role
            FROM itinerary_items
            WHERE id = ?
            """,
            (item_id,),
        ).fetchone()

    assert row is not None
    assert tuple(row) == (transport_event, "arrival")


def test_same_trip_invariant_covers_insert_and_child_updates(
    migrated_database: Path,
) -> None:
    event_a = _event_id(1)
    event_a_2 = _event_id(2)
    event_b = _event_id(3)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_a)
        _insert_event(connection, event_a_2)
        _insert_event(connection, event_b, trip_id=TRIP_B)
        _insert_item(
            connection,
            _item_id(1),
            event_id=event_a,
            event_role="single",
        )
        _insert_item(connection, _item_id(2), day_id=DAY_B, position=0)

        with pytest.raises(sqlite3.IntegrityError):
            _insert_item(
                connection,
                _item_id(3),
                day_id=DAY_B,
                position=1,
                event_id=event_a,
                event_role="single",
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE itinerary_items
                SET event_id = ?, event_role = 'single'
                WHERE id = ?
                """,
                (event_a_2, _item_id(2)),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                "UPDATE itinerary_items SET day_id = ? WHERE id = ?",
                (DAY_B, _item_id(1)),
            )

        connection.execute(
            """
            UPDATE itinerary_items
            SET event_id = ?, event_role = 'single'
            WHERE id = ?
            """,
            (event_b, _item_id(2)),
        )
        connection.execute(
            "UPDATE itinerary_items SET day_id = ? WHERE id = ?",
            (DAY_A_2, _item_id(1)),
        )


def test_same_trip_simultaneous_event_and_day_reassignment_uses_final_state(
    migrated_database: Path,
) -> None:
    event_a = _event_id(1)
    event_b = _event_id(2)
    item_id = _item_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_a)
        _insert_event(connection, event_b, trip_id=TRIP_B)
        _insert_item(
            connection,
            item_id,
            event_id=event_a,
            event_role="single",
        )

        connection.execute(
            """
            UPDATE itinerary_items
            SET event_id = ?, day_id = ?
            WHERE id = ?
            """,
            (event_b, DAY_B, item_id),
        )

        row = connection.execute(
            """
            SELECT event_id, day_id, event_role
            FROM itinerary_items
            WHERE id = ?
            """,
            (item_id,),
        ).fetchone()

    assert row is not None
    assert tuple(row) == (event_b, DAY_B, "single")


def test_same_trip_simultaneous_event_and_day_reassignment_rejects_final_mismatch(
    migrated_database: Path,
) -> None:
    event_a = _event_id(1)
    event_b = _event_id(2)
    item_id = _item_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_a)
        _insert_event(connection, event_b, trip_id=TRIP_B)
        _insert_item(
            connection,
            item_id,
            event_id=event_a,
            event_role="single",
        )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE itinerary_items
                SET event_id = ?, day_id = ?
                WHERE id = ?
                """,
                (event_b, DAY_A_2, item_id),
            )

        row = connection.execute(
            """
            SELECT event_id, day_id, event_role
            FROM itinerary_items
            WHERE id = ?
            """,
            (item_id,),
        ).fetchone()

    assert row is not None
    assert tuple(row) == (event_a, DAY_A, "single")


def test_same_trip_invariant_covers_parent_trip_updates(
    migrated_database: Path,
) -> None:
    event_id = _event_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_id)
        _insert_item(
            connection,
            _item_id(1),
            event_id=event_id,
            event_role="single",
        )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                "UPDATE days SET trip_id = ? WHERE id = ?",
                (TRIP_B, DAY_A),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                "UPDATE trip_events SET trip_id = ? WHERE id = ?",
                (TRIP_B, event_id),
            )


def test_event_delete_cascades_projections_and_preserves_legacy_and_place(
    migrated_database: Path,
) -> None:
    event_id = _event_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_id)
        _insert_item(
            connection,
            _item_id(1),
            position=0,
            event_id=event_id,
            event_role="single",
            place_id=PLACE_ID,
        )
        _insert_item(
            connection,
            _item_id(2),
            position=1,
            place_id=PLACE_ID,
        )

        connection.execute("DELETE FROM trip_events WHERE id = ?", (event_id,))

        items = [
            tuple(row)
            for row in connection.execute(
                "SELECT id, event_id, event_role FROM itinerary_items"
            ).fetchall()
        ]
        place_count = connection.execute(
            "SELECT count(*) FROM places WHERE id = ?",
            (PLACE_ID,),
        ).fetchone()[0]

    assert items == [(_item_id(2), None, None)]
    assert place_count == 1


def test_event_delete_cascades_all_roles_and_isolates_unrelated_rows(
    migrated_database: Path,
) -> None:
    deleted_event = _event_id(1)
    preserved_event = _event_id(2)
    departure_item = _item_id(1)
    arrival_item = _item_id(2)
    legacy_item = _item_id(3)
    preserved_projection = _item_id(4)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, deleted_event, category="transport")
        _insert_event(
            connection,
            preserved_event,
            trip_id=TRIP_B,
            category="other",
        )
        _insert_item(
            connection,
            departure_item,
            day_id=DAY_A,
            position=0,
            event_id=deleted_event,
            event_role="departure",
            place_id=PLACE_ID,
        )
        _insert_item(
            connection,
            arrival_item,
            day_id=DAY_A_2,
            position=0,
            event_id=deleted_event,
            event_role="arrival",
            place_id=PLACE_ID,
        )
        _insert_item(
            connection,
            legacy_item,
            day_id=DAY_A,
            position=1,
            place_id=PLACE_ID,
        )
        _insert_item(
            connection,
            preserved_projection,
            day_id=DAY_B,
            position=0,
            event_id=preserved_event,
            event_role="single",
            place_id=PLACE_ID,
        )

        connection.execute(
            "DELETE FROM trip_events WHERE id = ?",
            (deleted_event,),
        )

        events = [
            str(row["id"])
            for row in connection.execute(
                "SELECT id FROM trip_events ORDER BY id"
            ).fetchall()
        ]
        items = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT id, event_id, event_role
                FROM itinerary_items
                ORDER BY id
                """
            ).fetchall()
        ]
        days = {
            str(row["id"])
            for row in connection.execute("SELECT id FROM days").fetchall()
        }
        places = {
            str(row["id"])
            for row in connection.execute("SELECT id FROM places").fetchall()
        }
        foreign_key_violations = connection.execute(
            "PRAGMA foreign_key_check"
        ).fetchall()

    assert events == [preserved_event]
    assert items == [
        (legacy_item, None, None),
        (preserved_projection, preserved_event, "single"),
    ]
    assert days == {DAY_A, DAY_A_2, DAY_B}
    assert places == {PLACE_ID}
    assert foreign_key_violations == []


def test_projection_delete_preserves_event_and_place(
    migrated_database: Path,
) -> None:
    event_id = _event_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_id)
        _insert_item(
            connection,
            _item_id(1),
            event_id=event_id,
            event_role="single",
            place_id=PLACE_ID,
        )

        connection.execute(
            "DELETE FROM itinerary_items WHERE id = ?",
            (_item_id(1),),
        )

        assert connection.execute(
            "SELECT count(*) FROM trip_events WHERE id = ?",
            (event_id,),
        ).fetchone()[0] == 1
        assert connection.execute(
            "SELECT count(*) FROM places WHERE id = ?",
            (PLACE_ID,),
        ).fetchone()[0] == 1


def test_day_delete_removes_items_but_preserves_event_and_place(
    migrated_database: Path,
) -> None:
    event_id = _event_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_id)
        _insert_item(
            connection,
            _item_id(1),
            event_id=event_id,
            event_role="single",
            place_id=PLACE_ID,
        )

        connection.execute("DELETE FROM days WHERE id = ?", (DAY_A,))

        assert connection.execute(
            "SELECT count(*) FROM itinerary_items WHERE id = ?",
            (_item_id(1),),
        ).fetchone()[0] == 0
        assert connection.execute(
            "SELECT count(*) FROM trip_events WHERE id = ?",
            (event_id,),
        ).fetchone()[0] == 1
        assert connection.execute(
            "SELECT count(*) FROM places WHERE id = ?",
            (PLACE_ID,),
        ).fetchone()[0] == 1


def test_trip_delete_cascades_days_events_and_items_but_preserves_place(
    migrated_database: Path,
) -> None:
    event_id = _event_id(1)
    with existing_database_connection(migrated_database) as connection:
        _insert_base_fixture(connection)
        _insert_event(connection, event_id)
        _insert_item(
            connection,
            _item_id(1),
            event_id=event_id,
            event_role="single",
            place_id=PLACE_ID,
        )

        connection.execute("DELETE FROM trips WHERE id = ?", (TRIP_A,))

        assert connection.execute(
            "SELECT count(*) FROM days WHERE trip_id = ?",
            (TRIP_A,),
        ).fetchone()[0] == 0
        assert connection.execute(
            "SELECT count(*) FROM trip_events WHERE id = ?",
            (event_id,),
        ).fetchone()[0] == 0
        assert connection.execute(
            "SELECT count(*) FROM itinerary_items WHERE id = ?",
            (_item_id(1),),
        ).fetchone()[0] == 0
        assert connection.execute(
            "SELECT count(*) FROM places WHERE id = ?",
            (PLACE_ID,),
        ).fetchone()[0] == 1


def test_version_4_legacy_api_crud_and_exact_shapes_remain_unchanged(
    migrated_database: Path,
    test_settings: Settings,
) -> None:
    event_id = _event_id(99)
    projection_item_id = _item_id(99)
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection, TRIP_A, name="Trip A")
        _insert_day(connection, DAY_A, TRIP_A, "2026-08-01", 0)
        connection.execute(
            """
            INSERT INTO places (id, name, type)
            VALUES (?, 'Preserved place', 'place')
            """,
            (PLACE_ID,),
        )
        _insert_item(
            connection,
            LEGACY_ITEM_ID,
            place_id=PLACE_ID,
        )
        _insert_event(connection, event_id)
        _insert_item(
            connection,
            projection_item_id,
            position=1,
            event_id=event_id,
            event_role="single",
            place_id=PLACE_ID,
        )

    with TestClient(create_app(test_settings)) as client:
        trip = client.get("/api/trips/current")
        days = client.get(f"/api/trips/{TRIP_A}/days")
        day = client.get(f"/api/days/{DAY_A}")
        places = client.get("/api/places")
        place = client.get(f"/api/places/{PLACE_ID}")
        itinerary = client.get(f"/api/days/{DAY_A}/itinerary")
        detail = client.get(f"/api/itinerary-items/{LEGACY_ITEM_ID}")
        projection_detail = client.get(
            f"/api/itinerary-items/{projection_item_id}"
        )
        created = client.post(
            f"/api/days/{DAY_A}/itinerary-items",
            json={
                "id": NEW_LEGACY_ITEM_ID,
                "place_id": PLACE_ID,
                "title": "Created at version 4",
                "item_type": "task",
            },
        )
        with existing_database_connection(migrated_database) as connection:
            created_link_row = connection.execute(
                """
                SELECT event_id, event_role
                FROM itinerary_items
                WHERE id = ?
                """,
                (NEW_LEGACY_ITEM_ID,),
            ).fetchone()
            assert created_link_row is not None
            created_link = tuple(created_link_row)
        updated = client.patch(
            f"/api/days/{DAY_A}/itinerary-items/{NEW_LEGACY_ITEM_ID}",
            json={"title": "Updated at version 4"},
        )
        deleted = client.delete(
            f"/api/days/{DAY_A}/itinerary-items/{NEW_LEGACY_ITEM_ID}"
        )

    assert trip.status_code == 200
    assert days.status_code == 200
    assert day.status_code == 200
    assert places.status_code == 200
    assert place.status_code == 200
    assert itinerary.status_code == 200
    assert detail.status_code == 200
    assert projection_detail.status_code == 200
    assert created.status_code == 201
    assert updated.status_code == 200
    assert deleted.status_code == 200
    assert set(detail.json()) == ITEM_RESPONSE_FIELDS
    assert set(projection_detail.json()) == ITEM_RESPONSE_FIELDS
    assert all(
        set(item) == ITEM_RESPONSE_FIELDS
        for item in itinerary.json()["items"]
    )
    assert set(created.json()["item"]) == ITEM_RESPONSE_FIELDS
    assert set(updated.json()["item"]) == ITEM_RESPONSE_FIELDS
    assert deleted.json()["item"] is None
    assert updated.json()["item"]["title"] == "Updated at version 4"
    response_items = [*itinerary.json()["items"]]
    for mutation_response in (created, updated, deleted):
        response_items.extend(mutation_response.json()["itinerary"]["items"])
    assert all(
        "event_id" not in item and "event_role" not in item
        for item in response_items
    )
    assert "event_id" not in projection_detail.json()
    assert "event_role" not in projection_detail.json()

    with existing_database_connection(migrated_database) as connection:
        remaining = connection.execute(
            "SELECT id FROM itinerary_items ORDER BY position"
        ).fetchall()

    assert created_link == (None, None)
    assert [str(row["id"]) for row in remaining] == [
        LEGACY_ITEM_ID,
        projection_item_id,
    ]


def test_reopen_keeps_version_4_history_and_schema_stable(
    database_path: Path,
) -> None:
    first = migrate_database(database_path, require_temporary=True)
    with existing_database_connection(database_path) as connection:
        before = _projection_schema_snapshot(connection)

    second = migrate_database(database_path, require_temporary=True)
    with existing_database_connection(database_path) as connection:
        after = _projection_schema_snapshot(connection)

    assert first.applied_versions == second.applied_versions == (1, 2, 3, 4)
    assert after == before


def test_failed_0004_rolls_back_columns_objects_history_and_data_then_retries(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0003_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_base_fixture(connection)
        _insert_v3_legacy_item(
            connection,
            LEGACY_ITEM_ID,
            place_id=PLACE_ID,
        )
        legacy_before = _legacy_snapshot(connection)

    production_sql = PROJECTION_LINK_MIGRATION.read_text(encoding="utf-8")
    marker = "CREATE TRIGGER trigger_trip_events_projection_role_update"
    assert production_sql.count(marker) == 1
    broken_path = migrations_dir / PROJECTION_LINK_MIGRATION.name
    broken_path.write_text(
        production_sql.replace(marker, f"THIS IS NOT VALID SQL;\n\n{marker}"),
        encoding="utf-8",
    )

    with pytest.raises(MigrationError, match="0004"):
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    with existing_database_connection(database_path) as connection:
        column_names = {
            str(row["name"])
            for row in connection.execute(
                "PRAGMA table_info(itinerary_items)"
            ).fetchall()
        }
        objects = connection.execute(
            """
            SELECT name
            FROM sqlite_master
            WHERE name LIKE '%event_link%'
               OR name LIKE '%event_trip%'
               OR name LIKE '%event_role%'
               OR name LIKE '%projection_trip%'
               OR name LIKE '%projection_role%'
            """
        ).fetchall()
        history = [
            tuple(row)
            for row in connection.execute(
                "SELECT version, name FROM schema_migrations ORDER BY version"
            ).fetchall()
        ]
        legacy_after_failure = _legacy_snapshot(connection)

    assert "event_id" not in column_names
    assert "event_role" not in column_names
    assert objects == []
    assert history == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
        (3, "trip_events"),
    ]
    assert legacy_after_failure == legacy_before

    shutil.copyfile(PROJECTION_LINK_MIGRATION, broken_path)
    retried = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert retried.applied_versions == (1, 2, 3, 4)
    with existing_database_connection(database_path) as connection:
        assert _legacy_snapshot(connection) == legacy_before
        link_row = connection.execute(
            """
            SELECT event_id, event_role
            FROM itinerary_items
            WHERE id = ?
            """,
            (LEGACY_ITEM_ID,),
        ).fetchone()
        assert link_row is not None
        assert tuple(link_row) == (None, None)


def test_claimed_version_4_without_projection_columns_fails_closed(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0003_database(database_path, tmp_path)
    shutil.copyfile(
        PROJECTION_LINK_MIGRATION,
        migrations_dir / PROJECTION_LINK_MIGRATION.name,
    )
    with existing_database_connection(database_path) as connection:
        connection.execute(
            """
            INSERT INTO schema_migrations (version, name)
            VALUES (4, 'projection_links')
            """
        )

    with pytest.raises(MigrationError, match="projection link schema"):
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    with existing_database_connection(database_path) as connection:
        history = [
            tuple(row)
            for row in connection.execute(
                "SELECT version, name FROM schema_migrations ORDER BY version"
            ).fetchall()
        ]
        columns = {
            str(row["name"])
            for row in connection.execute(
                "PRAGMA table_info(itinerary_items)"
            ).fetchall()
        }

    assert history[-1] == (4, "projection_links")
    assert "event_id" not in columns
    assert "event_role" not in columns


def test_current_version_4_with_restrict_event_fk_fails_closed_without_replay(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0003_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_base_fixture(connection)
        _insert_v3_legacy_item(
            connection,
            LEGACY_ITEM_ID,
            place_id=PLACE_ID,
        )
        legacy_before = _legacy_snapshot(connection)

    production_sql = PROJECTION_LINK_MIGRATION.read_text(encoding="utf-8")
    expected_fk_sql = "REFERENCES trip_events(id) ON DELETE CASCADE"
    assert production_sql.count(expected_fk_sql) == 1
    corrupted_migration = migrations_dir / PROJECTION_LINK_MIGRATION.name
    corrupted_migration.write_text(
        production_sql.replace(
            expected_fk_sql,
            "REFERENCES trip_events(id) ON DELETE RESTRICT",
        ),
        encoding="utf-8",
    )

    with pytest.raises(MigrationError, match="projection link schema"):
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    with existing_database_connection(database_path) as connection:
        before_reopen = _projection_schema_snapshot(connection)
        history_before_reopen = [
            tuple(row)
            for row in connection.execute(
                "SELECT version, name FROM schema_migrations ORDER BY version"
            ).fetchall()
        ]
        foreign_keys_before_reopen = {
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
        legacy_after_first_failure = _legacy_snapshot(connection)

    with pytest.raises(MigrationError, match="projection link schema"):
        migrate_database(
            database_path,
            migrations_dir=migrations_dir,
            require_temporary=True,
        )

    with existing_database_connection(database_path) as connection:
        after_reopen = _projection_schema_snapshot(connection)
        history_after_reopen = [
            tuple(row)
            for row in connection.execute(
                "SELECT version, name FROM schema_migrations ORDER BY version"
            ).fetchall()
        ]
        foreign_keys_after_reopen = {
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
        legacy_after_reopen = _legacy_snapshot(connection)

    expected_history = [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
        (3, "trip_events"),
        (4, "projection_links"),
    ]
    assert history_before_reopen == expected_history
    assert history_after_reopen == expected_history
    assert (
        "event_id",
        "trip_events",
        "id",
        "RESTRICT",
    ) in foreign_keys_before_reopen
    assert (
        "event_id",
        "trip_events",
        "id",
        "CASCADE",
    ) not in foreign_keys_before_reopen
    assert foreign_keys_after_reopen == foreign_keys_before_reopen
    assert after_reopen == before_reopen
    assert legacy_after_first_failure == legacy_before
    assert legacy_after_reopen == legacy_before


@pytest.mark.parametrize(
    ("object_name", "object_type"),
    tuple(REQUIRED_SCHEMA_OBJECTS.items()),
)
def test_missing_critical_projection_object_fails_closed(
    migrated_database: Path,
    object_name: str,
    object_type: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        connection.execute(f"DROP {object_type.upper()} {object_name}")

    with pytest.raises(MigrationError, match="projection link schema"):
        migrate_database(migrated_database, require_temporary=True)

    with existing_database_connection(migrated_database) as connection:
        history = [
            int(row["version"])
            for row in connection.execute(
                "SELECT version FROM schema_migrations ORDER BY version"
            ).fetchall()
        ]
        missing = connection.execute(
            "SELECT 1 FROM sqlite_master WHERE name = ?",
            (object_name,),
        ).fetchone()

    assert history == [1, 2, 3, 4]
    assert missing is None
