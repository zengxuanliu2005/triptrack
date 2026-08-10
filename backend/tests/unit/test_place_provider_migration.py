from __future__ import annotations

import hashlib
import math
import shutil
import sqlite3
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

import app.db.migrations as migrations_module
from app.config import Settings
from app.db.connection import (
    existing_database_connection,
    migration_database_connection,
)
from app.db.migrations import (
    DEFAULT_MIGRATIONS_DIR,
    Migration,
    MigrationError,
    _apply_migration,
    migrate_database,
)
from app.main import create_app

CORE_MIGRATION = DEFAULT_MIGRATIONS_DIR / "0001_core_schema.sql"
PLACE_PROVIDER_MIGRATION = (
    DEFAULT_MIGRATIONS_DIR / "0002_place_provider_metadata.sql"
)
CORE_MIGRATION_SHA256 = (
    "845bbc2466ea4746162c914ecb1b8ecd9f56eed1e0732b76f2df4c3496556c6e"
)
PLACE_PROVIDER_MIGRATION_SHA256 = (
    "e25640c82b80a619f20e3192e4ce894072b376821eef27b95bb824df8bba75c2"
)

TRIP_ID = "10000000-0000-4000-8000-000000000001"
DAY_ID = "20000000-0000-4000-8000-000000000001"
PLACE_ID = "30000000-0000-4000-8000-000000000001"
SECOND_PLACE_ID = "30000000-0000-4000-8000-000000000002"
THIRD_PLACE_ID = "30000000-0000-4000-8000-000000000003"
FIRST_ITEM_ID = "40000000-0000-4000-8000-000000000001"
SECOND_ITEM_ID = "40000000-0000-4000-8000-000000000002"
NEW_ITEM_ID = "40000000-0000-4000-8000-000000000003"

EARLY_TIMESTAMP = "2026-08-01T08:00:00.000Z"
MIDDLE_TIMESTAMP = "2026-08-01T09:00:00.000Z"
LATE_TIMESTAMP = "2026-08-01T10:00:00.000Z"

LEGACY_PLACE_COLUMNS = (
    "id",
    "name",
    "type",
    "address",
    "longitude",
    "latitude",
    "amap_poi_id",
    "navigation_note",
    "description",
    "needs_location_review",
    "created_at",
    "updated_at",
)
PLACE_RESPONSE_FIELDS = {
    "id",
    "name",
    "type",
    "address",
    "longitude",
    "latitude",
    "amap_poi_id",
    "navigation_note",
    "description",
    "needs_location_review",
    "created_at",
    "updated_at",
}
ITINERARY_ITEM_RESPONSE_FIELDS = {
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
    "place",
}


def _prepare_0001_database(
    database_path: Path,
    tmp_path: Path,
) -> Path:
    migrations_dir = tmp_path / "legacy-migrations"
    migrations_dir.mkdir()
    shutil.copyfile(CORE_MIGRATION, migrations_dir / CORE_MIGRATION.name)

    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )

    assert status.current_version == status.latest_version == 1
    assert status.applied_versions == (1,)
    return migrations_dir


def _upgrade_to_0002(
    database_path: Path,
    migrations_dir: Path,
) -> None:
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


def _insert_trip_and_day(connection: sqlite3.Connection) -> None:
    connection.execute(
        """
        INSERT INTO trips (
            id, name, start_date, end_date, timezone
        )
        VALUES (
            ?, 'Provider migration trip',
            '2026-08-01', '2026-08-01', 'Asia/Shanghai'
        )
        """,
        (TRIP_ID,),
    )
    connection.execute(
        """
        INSERT INTO days (
            id, trip_id, date, title, position
        )
        VALUES (?, ?, '2026-08-01', 'Provider migration day', 0)
        """,
        (DAY_ID, TRIP_ID),
    )


def _insert_legacy_place(
    connection: sqlite3.Connection,
    *,
    place_id: str,
    name: str,
    created_at: str,
    longitude: float | None = 102.7001,
    latitude: float | None = 25.0401,
    amap_poi_id: str | None = None,
    needs_location_review: int = 0,
) -> None:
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
            created_at,
            updated_at
        )
        VALUES (
            ?, ?, 'fixture_type', ?, ?, ?, ?, ?, ?, ?, ?, ?
        )
        """,
        (
            place_id,
            name,
            f"Address for {name}",
            longitude,
            latitude,
            amap_poi_id,
            f"Navigation for {name}",
            f"Description for {name}",
            needs_location_review,
            created_at,
            created_at,
        ),
    )


def _insert_item(
    connection: sqlite3.Connection,
    *,
    item_id: str,
    place_id: str,
    position: int,
) -> None:
    connection.execute(
        """
        INSERT INTO itinerary_items (
            id, day_id, place_id, title, item_type, position
        )
        VALUES (?, ?, ?, ?, 'place', ?)
        """,
        (item_id, DAY_ID, place_id, f"Item {position}", position),
    )


def _legacy_place_snapshot(
    connection: sqlite3.Connection,
) -> list[tuple[object, ...]]:
    columns = ", ".join(LEGACY_PLACE_COLUMNS)
    return [
        tuple(row)
        for row in connection.execute(
            f"SELECT {columns} FROM places ORDER BY id"
        ).fetchall()
    ]


def _provider_rows(
    connection: sqlite3.Connection,
) -> dict[str, tuple[object, ...]]:
    return {
        str(row["id"]): (
            row["source_provider"],
            row["source_ref"],
            row["source_fetched_at"],
            row["coordinate_system"],
            row["needs_location_review"],
        )
        for row in connection.execute(
            """
            SELECT
                id,
                source_provider,
                source_ref,
                source_fetched_at,
                coordinate_system,
                needs_location_review
            FROM places
            ORDER BY id
            """
        ).fetchall()
    }


def test_0001_core_schema_checksum_is_unchanged() -> None:
    digest = hashlib.sha256(CORE_MIGRATION.read_bytes()).hexdigest()

    assert digest == CORE_MIGRATION_SHA256


def test_0002_place_provider_metadata_checksum_is_unchanged() -> None:
    digest = hashlib.sha256(PLACE_PROVIDER_MIGRATION.read_bytes()).hexdigest()

    assert digest == PLACE_PROVIDER_MIGRATION_SHA256


def test_fresh_database_applies_final_place_provider_schema(
    database_path: Path,
    test_settings: Settings,
) -> None:
    status = migrate_database(database_path, require_temporary=True)

    with existing_database_connection(database_path) as connection:
        columns = {
            str(row["name"]): row
            for row in connection.execute("PRAGMA table_info(places)").fetchall()
        }
        index_row = connection.execute(
            """
            SELECT sql
            FROM sqlite_master
            WHERE type = 'index'
              AND name = 'index_places_authoritative_source_identity'
            """
        ).fetchone()
        trigger_names = {
            str(row["name"])
            for row in connection.execute(
                """
                SELECT name
                FROM sqlite_master
                WHERE type = 'trigger' AND tbl_name = 'places'
                """
            ).fetchall()
        }
        migrations = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        integrity_check = connection.execute(
            "PRAGMA integrity_check"
        ).fetchone()[0]
        foreign_key_violations = connection.execute(
            "PRAGMA foreign_key_check"
        ).fetchall()

    assert status.current_version == status.latest_version == 4
    assert status.applied_versions == (1, 2, 3, 4)
    assert set(columns) >= {
        "source_provider",
        "source_ref",
        "source_fetched_at",
        "coordinate_system",
    }
    assert columns["source_provider"]["notnull"] == 1
    assert columns["source_provider"]["dflt_value"] == "'manual'"
    assert columns["source_ref"]["notnull"] == 0
    assert columns["source_ref"]["dflt_value"] is None
    assert columns["source_fetched_at"]["notnull"] == 0
    assert columns["source_fetched_at"]["dflt_value"] is None
    assert columns["coordinate_system"]["notnull"] == 1
    assert columns["coordinate_system"]["dflt_value"] == "'unknown'"
    assert index_row is not None
    assert "WHERE source_provider = 'amap'" in str(index_row["sql"])
    assert trigger_names == {
        "trigger_places_provider_identity_insert",
        "trigger_places_provider_identity_update",
    }
    assert migrations == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
        (3, "trip_events"),
        (4, "projection_links"),
    ]
    assert integrity_check == "ok"
    assert foreign_key_violations == []

    with TestClient(create_app(test_settings)) as client:
        assert client.get("/api/health").status_code == 200
        places = client.get("/api/places")

    assert places.status_code == 200
    assert places.json() == []


def test_place_provider_defaults_and_constraints(
    migrated_database: Path,
) -> None:
    def fixture_place_id(number: int) -> str:
        return f"30000000-0000-4000-8000-{number:012d}"

    with existing_database_connection(migrated_database) as connection:
        connection.execute(
            """
            INSERT INTO places (id, name, type)
            VALUES (?, 'Manual one', 'place')
            """,
            (PLACE_ID,),
        )
        connection.execute(
            """
            INSERT INTO places (id, name, type)
            VALUES (?, 'Manual two', 'place')
            """,
            (SECOND_PLACE_ID,),
        )
        defaults = connection.execute(
            """
            SELECT
                source_provider,
                source_ref,
                source_fetched_at,
                coordinate_system,
                needs_location_review
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()

        connection.execute(
            """
            INSERT INTO places (
                id,
                name,
                type,
                amap_poi_id,
                source_provider,
                source_ref,
                source_fetched_at,
                coordinate_system
            )
            VALUES (
                ?, 'AMap one', 'place', 'POI-CONSTRAINT',
                'amap', 'POI-CONSTRAINT',
                '2026-08-01T08:00:00.000Z', 'gcj02'
            )
            """,
            (THIRD_PLACE_ID,),
        )
        connection.execute(
            """
            INSERT INTO places (
                id, name, type, source_provider, source_ref
            )
            VALUES (?, 'AMap two', 'place', 'amap', 'POI-B')
            """,
            (fixture_place_id(4),),
        )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, source_provider, source_ref
                )
                VALUES (
                    ?,
                    'Duplicate AMap', 'place', 'amap', 'POI-CONSTRAINT'
                )
                """,
                (fixture_place_id(5),),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, source_provider, source_ref
                )
                VALUES (
                    ?,
                    'Manual with ref', 'place', 'manual', 'not-allowed'
                )
                """,
                (fixture_place_id(6),),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, source_provider, source_ref
                )
                VALUES (
                    ?,
                    'AMap without ref', 'place', 'amap', NULL
                )
                """,
                (fixture_place_id(7),),
            )

        blank_refs = ("", "   ", "\t", "\r\n", "\v\f")
        for offset, source_ref in enumerate(blank_refs, start=8):
            with pytest.raises(sqlite3.IntegrityError):
                connection.execute(
                    """
                    INSERT INTO places (
                        id, name, type, source_provider, source_ref
                    )
                    VALUES (?, 'Blank AMap ref', 'place', 'amap', ?)
                    """,
                    (fixture_place_id(offset), source_ref),
                )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, source_provider, source_ref
                )
                VALUES (?, 'Binary AMap ref', 'place', 'amap', ?)
                """,
                (fixture_place_id(13), sqlite3.Binary(b"POI-BLOB")),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, source_provider
                )
                VALUES (
                    ?,
                    'Unknown provider', 'place', 'google'
                )
                """,
                (fixture_place_id(14),),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, coordinate_system
                )
                VALUES (
                    ?,
                    'Unknown coordinate enum', 'place', 'bd09'
                )
                """,
                (fixture_place_id(15),),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, source_fetched_at
                )
                VALUES (
                    ?,
                    'Bad fetched time', 'place', '2026-08-01 08:00:00'
                )
                """,
                (fixture_place_id(16),),
            )

        connection.execute(
            """
            UPDATE places
            SET source_provider = 'amap', source_ref = 'POI-C'
            WHERE id = ?
            """,
            (PLACE_ID,),
        )
        connection.execute(
            """
            UPDATE places
            SET source_provider = 'manual', source_ref = NULL
            WHERE id = ?
            """,
            (PLACE_ID,),
        )
        connection.execute(
            """
            UPDATE places
            SET source_provider = 'amap', source_ref = 'POI-C'
            WHERE id = ?
            """,
            (PLACE_ID,),
        )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE places
                SET source_ref = 'not-allowed'
                WHERE id = ?
                """,
                (SECOND_PLACE_ID,),
            )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE places
                SET source_ref = NULL
                WHERE id = ?
                """,
                (PLACE_ID,),
            )
        for source_ref in blank_refs:
            with pytest.raises(sqlite3.IntegrityError):
                connection.execute(
                    """
                    UPDATE places
                    SET source_ref = ?
                    WHERE id = ?
                    """,
                    (source_ref, PLACE_ID),
                )

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE places
                SET source_ref = ?
                WHERE id = ?
                """,
                (sqlite3.Binary(b"POI-BINARY"), PLACE_ID),
            )
        identity_after_binary_update = connection.execute(
            """
            SELECT source_provider, source_ref
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()

        connection.execute(
            """
            UPDATE places
            SET source_ref = 'POI-D'
            WHERE id = ?
            """,
            (PLACE_ID,),
        )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                UPDATE places
                SET source_ref = 'POI-CONSTRAINT'
                WHERE id = ?
                """,
                (PLACE_ID,),
            )

        authoritative_refs = {
            str(row["source_ref"])
            for row in connection.execute(
                """
                SELECT source_ref
                FROM places
                WHERE source_provider = 'amap'
                """
            ).fetchall()
        }
        transitioned_identity = connection.execute(
            """
            SELECT source_provider, source_ref
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()

    assert defaults is not None
    assert tuple(defaults) == ("manual", None, None, "unknown", 1)
    assert identity_after_binary_update is not None
    assert tuple(identity_after_binary_update) == ("amap", "POI-C")
    assert authoritative_refs == {"POI-CONSTRAINT", "POI-B", "POI-D"}
    assert transitioned_identity is not None
    assert tuple(transitioned_identity) == ("amap", "POI-D")


def test_unique_legacy_amap_poi_becomes_authoritative_identity(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_legacy_place(
            connection,
            place_id=PLACE_ID,
            name="Unique AMap place",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id="POI-A",
        )

    _upgrade_to_0002(database_path, migrations_dir)

    with existing_database_connection(database_path) as connection:
        row = connection.execute(
            """
            SELECT
                source_provider,
                source_ref,
                source_fetched_at,
                coordinate_system,
                needs_location_review,
                amap_poi_id
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()

    assert row is not None
    assert tuple(row) == (
        "amap",
        "POI-A",
        None,
        "gcj02",
        0,
        "POI-A",
    )


def test_blank_legacy_amap_poi_values_remain_manual_and_unchanged(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    fixtures = (
        (PLACE_ID, "Null POI", None),
        (SECOND_PLACE_ID, "Empty POI one", ""),
        (THIRD_PLACE_ID, "Empty POI two", ""),
        ("30000000-0000-4000-8000-000000000004", "Spaces one", "   "),
        ("30000000-0000-4000-8000-000000000005", "Spaces two", "   "),
        ("30000000-0000-4000-8000-000000000006", "Tab-only POI", "\t"),
        ("30000000-0000-4000-8000-000000000007", "Nonblank POI", "POI-A"),
        (
            "30000000-0000-4000-8000-000000000008",
            "Padded nonblank POI",
            "  POI-B  ",
        ),
    )
    with existing_database_connection(database_path) as connection:
        for place_id, name, amap_poi_id in fixtures:
            _insert_legacy_place(
                connection,
                place_id=place_id,
                name=name,
                created_at=EARLY_TIMESTAMP,
                amap_poi_id=amap_poi_id,
            )

    _upgrade_to_0002(database_path, migrations_dir)

    with existing_database_connection(database_path) as connection:
        rows = {
            str(row["id"]): (
                row["amap_poi_id"],
                row["source_provider"],
                row["source_ref"],
            )
            for row in connection.execute(
                """
                SELECT id, amap_poi_id, source_provider, source_ref
                FROM places
                ORDER BY id
                """
            ).fetchall()
        }

    for place_id, _, amap_poi_id in fixtures[:6]:
        assert rows[place_id] == (amap_poi_id, "manual", None)
    assert rows[fixtures[6][0]] == ("POI-A", "amap", "POI-A")
    assert rows[fixtures[7][0]] == (
        "  POI-B  ",
        "amap",
        "  POI-B  ",
    )


def test_duplicate_amap_poi_backfill_preserves_rows_fields_and_references(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_trip_and_day(connection)
        _insert_legacy_place(
            connection,
            place_id=PLACE_ID,
            name="Later reviewed duplicate",
            created_at=MIDDLE_TIMESTAMP,
            amap_poi_id="POI-DUP",
        )
        _insert_legacy_place(
            connection,
            place_id=SECOND_PLACE_ID,
            name="Earliest canonical duplicate",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id="POI-DUP",
        )
        _insert_legacy_place(
            connection,
            place_id=THIRD_PLACE_ID,
            name="Unreviewed duplicate",
            created_at=LATE_TIMESTAMP,
            longitude=None,
            latitude=None,
            amap_poi_id="POI-DUP",
            needs_location_review=1,
        )
        _insert_item(
            connection,
            item_id=FIRST_ITEM_ID,
            place_id=SECOND_PLACE_ID,
            position=0,
        )
        _insert_item(
            connection,
            item_id=SECOND_ITEM_ID,
            place_id=PLACE_ID,
            position=1,
        )
        places_before = _legacy_place_snapshot(connection)
        references_before = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT id, place_id
                FROM itinerary_items
                ORDER BY id
                """
            ).fetchall()
        ]

    _upgrade_to_0002(database_path, migrations_dir)

    with existing_database_connection(database_path) as connection:
        places_after = _legacy_place_snapshot(connection)
        references_after = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT id, place_id
                FROM itinerary_items
                ORDER BY id
                """
            ).fetchall()
        ]
        provider_rows = _provider_rows(connection)
        foreign_key_violations = connection.execute(
            "PRAGMA foreign_key_check"
        ).fetchall()

    assert places_after == places_before
    assert references_after == references_before
    assert len(places_after) == 3
    assert provider_rows == {
        PLACE_ID: ("manual", None, None, "gcj02", 0),
        SECOND_PLACE_ID: ("amap", "POI-DUP", None, "gcj02", 0),
        THIRD_PLACE_ID: ("manual", None, None, "unknown", 1),
    }
    assert foreign_key_violations == []


def test_duplicate_amap_poi_tie_breaks_by_lexical_id(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_legacy_place(
            connection,
            place_id=SECOND_PLACE_ID,
            name="Lexically larger",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id="POI-TIE",
        )
        _insert_legacy_place(
            connection,
            place_id=PLACE_ID,
            name="Lexically smaller",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id="POI-TIE",
        )

    _upgrade_to_0002(database_path, migrations_dir)

    with existing_database_connection(database_path) as connection:
        rows = _provider_rows(connection)

    assert rows[PLACE_ID][:2] == ("amap", "POI-TIE")
    assert rows[SECOND_PLACE_ID][:2] == ("manual", None)


@pytest.mark.parametrize(
    (
        "case",
        "longitude",
        "latitude",
        "amap_poi_id",
        "review",
        "bypass_0001_check",
        "expected_provider",
        "expected_ref",
        "expected_system",
        "expected_review",
    ),
    [
        (
            "reviewed_manual",
            102.7001,
            25.0401,
            None,
            0,
            False,
            "manual",
            None,
            "gcj02",
            0,
        ),
        (
            "reviewed_amap",
            102.7001,
            25.0401,
            "POI-COORDINATE",
            0,
            False,
            "amap",
            "POI-COORDINATE",
            "gcj02",
            0,
        ),
        (
            "unreviewed_manual",
            102.7001,
            25.0401,
            None,
            1,
            False,
            "manual",
            None,
            "unknown",
            1,
        ),
        (
            "unreviewed_amap",
            102.7001,
            25.0401,
            "POI-COORDINATE",
            1,
            False,
            "amap",
            "POI-COORDINATE",
            "unknown",
            1,
        ),
        (
            "both_missing",
            None,
            None,
            None,
            0,
            False,
            "manual",
            None,
            "unknown",
            1,
        ),
        (
            "longitude_only",
            102.7001,
            None,
            None,
            0,
            True,
            "manual",
            None,
            "unknown",
            1,
        ),
        (
            "latitude_only",
            None,
            25.0401,
            None,
            0,
            True,
            "manual",
            None,
            "unknown",
            1,
        ),
        (
            "longitude_above_range",
            180.0001,
            0.0,
            "POI-COORDINATE",
            0,
            True,
            "amap",
            "POI-COORDINATE",
            "unknown",
            1,
        ),
        (
            "longitude_below_range",
            -180.0001,
            0.0,
            None,
            0,
            True,
            "manual",
            None,
            "unknown",
            1,
        ),
        (
            "latitude_above_range",
            0.0,
            90.0001,
            None,
            0,
            True,
            "manual",
            None,
            "unknown",
            1,
        ),
        (
            "latitude_below_range",
            0.0,
            -90.0001,
            None,
            0,
            True,
            "manual",
            None,
            "unknown",
            1,
        ),
        (
            "lower_boundaries",
            -180.0,
            -90.0,
            None,
            0,
            False,
            "manual",
            None,
            "gcj02",
            0,
        ),
        (
            "upper_boundaries",
            180.0,
            90.0,
            None,
            0,
            False,
            "manual",
            None,
            "gcj02",
            0,
        ),
        (
            "positive_infinity",
            math.inf,
            0.0,
            None,
            0,
            True,
            "manual",
            None,
            "unknown",
            1,
        ),
    ],
    ids=lambda parameters: parameters if isinstance(parameters, str) else None,
)
def test_coordinate_trust_backfill_is_independent_of_provider_identity(
    database_path: Path,
    tmp_path: Path,
    case: str,
    longitude: float | None,
    latitude: float | None,
    amap_poi_id: str | None,
    review: int,
    bypass_0001_check: bool,
    expected_provider: str,
    expected_ref: str | None,
    expected_system: str,
    expected_review: int,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        if bypass_0001_check:
            connection.execute("PRAGMA ignore_check_constraints = ON")
        try:
            _insert_legacy_place(
                connection,
                place_id=PLACE_ID,
                name=f"Coordinate case {case}",
                created_at=EARLY_TIMESTAMP,
                longitude=longitude,
                latitude=latitude,
                amap_poi_id=amap_poi_id,
                needs_location_review=review,
            )
        finally:
            if bypass_0001_check:
                connection.execute("PRAGMA ignore_check_constraints = OFF")

    _upgrade_to_0002(database_path, migrations_dir)

    with existing_database_connection(database_path) as connection:
        row = connection.execute(
            """
            SELECT
                longitude,
                latitude,
                source_provider,
                source_ref,
                coordinate_system,
                needs_location_review
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()
        ignored_checks = connection.execute(
            "PRAGMA ignore_check_constraints"
        ).fetchone()[0]

    assert row is not None
    assert row["longitude"] == longitude
    assert row["latitude"] == latitude
    assert row["source_provider"] == expected_provider
    assert row["source_ref"] == expected_ref
    assert row["coordinate_system"] == expected_system
    assert row["needs_location_review"] == expected_review
    assert ignored_checks == 0


def test_reopening_database_does_not_repeat_0002_backfill(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_legacy_place(
            connection,
            place_id=PLACE_ID,
            name="Stable reopen place",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id="POI-STABLE",
        )

    _upgrade_to_0002(database_path, migrations_dir)
    with existing_database_connection(database_path) as connection:
        state_before = {
            "places": [
                tuple(row)
                for row in connection.execute(
                    "SELECT * FROM places ORDER BY id"
                ).fetchall()
            ],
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
            "schema": [
                tuple(row)
                for row in connection.execute(
                    """
                    SELECT type, name, tbl_name, sql
                    FROM sqlite_master
                    WHERE tbl_name = 'places'
                    ORDER BY type, name
                    """
                ).fetchall()
            ],
        }

    status = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )

    with existing_database_connection(database_path) as connection:
        state_after = {
            "places": [
                tuple(row)
                for row in connection.execute(
                    "SELECT * FROM places ORDER BY id"
                ).fetchall()
            ],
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
            "schema": [
                tuple(row)
                for row in connection.execute(
                    """
                    SELECT type, name, tbl_name, sql
                    FROM sqlite_master
                    WHERE tbl_name = 'places'
                    ORDER BY type, name
                    """
                ).fetchall()
            ],
        }

    assert status.applied_versions == (1, 2)
    assert state_after == state_before


def test_successful_0002_restores_check_enforcement_on_same_connection(
    database_path: Path,
    tmp_path: Path,
) -> None:
    _prepare_0001_database(database_path, tmp_path)
    migration = Migration(
        version=2,
        name="place_provider_metadata",
        path=PLACE_PROVIDER_MIGRATION,
    )

    with migration_database_connection(database_path) as connection:
        _apply_migration(connection, migration)

        ignored_checks = connection.execute(
            "PRAGMA ignore_check_constraints"
        ).fetchone()[0]
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, longitude, latitude
                )
                VALUES (?, 'Invalid pair', 'place', 102.7, NULL)
                """,
                (PLACE_ID,),
            )

    assert ignored_checks == 0


def test_failed_0002_restores_checks_rolls_back_and_can_retry(
    database_path: Path,
    tmp_path: Path,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        connection.execute("PRAGMA ignore_check_constraints = ON")
        try:
            _insert_legacy_place(
                connection,
                place_id=PLACE_ID,
                name="Malformed rollback place",
                created_at=EARLY_TIMESTAMP,
                longitude=102.7001,
                latitude=None,
                amap_poi_id="POI-ROLLBACK",
            )
        finally:
            connection.execute("PRAGMA ignore_check_constraints = OFF")
        assert connection.execute(
            "PRAGMA ignore_check_constraints"
        ).fetchone()[0] == 0
        places_before = _legacy_place_snapshot(connection)

    pragma_off = "PRAGMA ignore_check_constraints = OFF;"
    production_sql = PLACE_PROVIDER_MIGRATION.read_text(encoding="utf-8")
    assert production_sql.count(pragma_off) == 1
    broken_path = migrations_dir / PLACE_PROVIDER_MIGRATION.name
    broken_path.write_text(
        production_sql.replace(
            pragma_off,
            f"THIS IS NOT VALID SQL;\n{pragma_off}",
            1,
        ),
        encoding="utf-8",
    )
    broken_migration = Migration(
        version=2,
        name="place_provider_metadata",
        path=broken_path,
    )
    production_migration = Migration(
        version=2,
        name="place_provider_metadata",
        path=PLACE_PROVIDER_MIGRATION,
    )

    with migration_database_connection(database_path) as connection:
        with pytest.raises(MigrationError, match="0002"):
            _apply_migration(connection, broken_migration)

        ignored_checks_after_failure = connection.execute(
            "PRAGMA ignore_check_constraints"
        ).fetchone()[0]
        columns = {
            str(row["name"])
            for row in connection.execute("PRAGMA table_info(places)").fetchall()
        }
        places_after = _legacy_place_snapshot(connection)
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
        provider_objects = connection.execute(
            """
            SELECT type, name
            FROM sqlite_master
            WHERE name IN (
                'trigger_places_provider_identity_insert',
                'trigger_places_provider_identity_update',
                'index_places_authoritative_source_identity'
            )
            """
        ).fetchall()
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, longitude, latitude
                )
                VALUES (?, 'Unsafe after failure', 'place', 102.7, NULL)
                """,
                (SECOND_PLACE_ID,),
            )

        assert ignored_checks_after_failure == 0
        assert {
            "source_provider",
            "source_ref",
            "source_fetched_at",
            "coordinate_system",
        }.isdisjoint(columns)
        assert places_after == places_before
        assert history == [(1, "core_schema")]
        assert provider_objects == []

        _apply_migration(connection, production_migration)

        ignored_checks_after_retry = connection.execute(
            "PRAGMA ignore_check_constraints"
        ).fetchone()[0]
        migrated_row = connection.execute(
            """
            SELECT
                longitude,
                latitude,
                source_provider,
                source_ref,
                coordinate_system,
                needs_location_review
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()
        history_after_retry = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, longitude, latitude
                )
                VALUES (?, 'Unsafe after retry', 'place', 102.7, NULL)
                """,
                (THIRD_PLACE_ID,),
            )

    assert ignored_checks_after_retry == 0
    assert migrated_row is not None
    assert tuple(migrated_row) == (
        102.7001,
        None,
        "amap",
        "POI-ROLLBACK",
        "unknown",
        1,
    )
    assert history_after_retry == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
    ]

    shutil.copyfile(PLACE_PROVIDER_MIGRATION, broken_path)
    reopened = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    assert reopened.applied_versions == (1, 2)


def test_failed_migration_and_failed_safety_cleanup_closes_connection(
    database_path: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_legacy_place(
            connection,
            place_id=PLACE_ID,
            name="Fail-closed rollback place",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id="POI-FAIL-CLOSED",
        )
        places_before = _legacy_place_snapshot(connection)

    pragma_off = "PRAGMA ignore_check_constraints = OFF;"
    production_sql = PLACE_PROVIDER_MIGRATION.read_text(encoding="utf-8")
    broken_path = migrations_dir / PLACE_PROVIDER_MIGRATION.name
    broken_path.write_text(
        production_sql.replace(
            pragma_off,
            f"THIS IS NOT VALID SQL;\n{pragma_off}",
            1,
        ),
        encoding="utf-8",
    )
    broken_migration = Migration(
        version=2,
        name="place_provider_metadata",
        path=broken_path,
    )
    original_safety_check = (
        migrations_module._ensure_check_constraints_enforced
    )
    safety_check_calls = 0

    def fail_cleanup(connection: sqlite3.Connection) -> None:
        nonlocal safety_check_calls
        safety_check_calls += 1
        if safety_check_calls == 1:
            original_safety_check(connection)
            return
        raise sqlite3.OperationalError("injected safety cleanup failure")

    with monkeypatch.context() as cleanup_patch:
        cleanup_patch.setattr(
            migrations_module,
            "_ensure_check_constraints_enforced",
            fail_cleanup,
        )
        with migration_database_connection(database_path) as connection:
            with pytest.raises(
                MigrationError,
                match="Migration 0002 could not be applied",
            ) as caught:
                _apply_migration(connection, broken_migration)

            with pytest.raises(sqlite3.ProgrammingError):
                connection.execute("SELECT 1")

    assert safety_check_calls == 2
    assert isinstance(caught.value.__cause__, sqlite3.Error)
    assert "syntax error" in str(caught.value.__cause__).casefold()
    notes = (
        *getattr(caught.value, "__notes__", ()),
        *getattr(caught.value.__cause__, "__notes__", ()),
    )
    assert any(
        "safety cleanup failed" in note
        and "closed and invalidated" in note
        for note in notes
    )

    with existing_database_connection(database_path) as connection:
        ignored_checks = connection.execute(
            "PRAGMA ignore_check_constraints"
        ).fetchone()[0]
        columns = {
            str(row["name"])
            for row in connection.execute("PRAGMA table_info(places)").fetchall()
        }
        places_after = _legacy_place_snapshot(connection)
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
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, longitude, latitude
                )
                VALUES (?, 'Unsafe reopened write', 'place', 102.7, NULL)
                """,
                (SECOND_PLACE_ID,),
            )

    assert ignored_checks == 0
    assert {
        "source_provider",
        "source_ref",
        "source_fetched_at",
        "coordinate_system",
    }.isdisjoint(columns)
    assert places_after == places_before
    assert history == [(1, "core_schema")]

    shutil.copyfile(PLACE_PROVIDER_MIGRATION, broken_path)
    retried = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )

    assert retried.applied_versions == (1, 2)
    with existing_database_connection(database_path) as connection:
        migrated_identity = connection.execute(
            """
            SELECT source_provider, source_ref
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()

    assert migrated_identity is not None
    assert tuple(migrated_identity) == ("amap", "POI-FAIL-CLOSED")


def test_committed_migration_and_failed_safety_cleanup_closes_connection(
    database_path: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    shutil.copyfile(
        PLACE_PROVIDER_MIGRATION,
        migrations_dir / PLACE_PROVIDER_MIGRATION.name,
    )
    with existing_database_connection(database_path) as connection:
        _insert_legacy_place(
            connection,
            place_id=PLACE_ID,
            name="Committed cleanup failure place",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id="POI-COMMITTED",
        )

    migration = Migration(
        version=2,
        name="place_provider_metadata",
        path=PLACE_PROVIDER_MIGRATION,
    )
    original_safety_check = (
        migrations_module._ensure_check_constraints_enforced
    )
    safety_check_calls = 0

    def fail_cleanup(connection: sqlite3.Connection) -> None:
        nonlocal safety_check_calls
        safety_check_calls += 1
        if safety_check_calls == 1:
            original_safety_check(connection)
            return
        raise sqlite3.OperationalError("injected safety cleanup failure")

    with monkeypatch.context() as cleanup_patch:
        cleanup_patch.setattr(
            migrations_module,
            "_ensure_check_constraints_enforced",
            fail_cleanup,
        )
        with migration_database_connection(database_path) as connection:
            with pytest.raises(
                MigrationError,
                match=(
                    "Migration 0002 transaction completed, but SQLite CHECK "
                    "constraint safety cleanup failed"
                ),
            ) as caught:
                _apply_migration(connection, migration)

            with pytest.raises(sqlite3.ProgrammingError):
                connection.execute("SELECT 1")

    assert safety_check_calls == 2
    assert isinstance(caught.value.__cause__, sqlite3.OperationalError)
    assert "injected safety cleanup failure" in str(caught.value.__cause__)
    assert any(
        "closed and invalidated" in note
        for note in getattr(caught.value, "__notes__", ())
    )

    with existing_database_connection(database_path) as connection:
        ignored_checks = connection.execute(
            "PRAGMA ignore_check_constraints"
        ).fetchone()[0]
        history_before_reopen = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        migrated_state_before_reopen = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT
                    id,
                    amap_poi_id,
                    source_provider,
                    source_ref,
                    coordinate_system,
                    needs_location_review
                FROM places
                ORDER BY id
                """
            ).fetchall()
        ]
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO places (
                    id, name, type, longitude, latitude
                )
                VALUES (?, 'Unsafe committed write', 'place', 102.7, NULL)
                """,
                (SECOND_PLACE_ID,),
            )

    assert ignored_checks == 0
    assert history_before_reopen == [
        (1, "core_schema"),
        (2, "place_provider_metadata"),
    ]
    assert migrated_state_before_reopen == [
        (
            PLACE_ID,
            "POI-COMMITTED",
            "amap",
            "POI-COMMITTED",
            "gcj02",
            0,
        )
    ]

    reopened = migrate_database(
        database_path,
        migrations_dir=migrations_dir,
        require_temporary=True,
    )
    with existing_database_connection(database_path) as connection:
        history_after_reopen = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT version, name
                FROM schema_migrations
                ORDER BY version
                """
            ).fetchall()
        ]
        migrated_state_after_reopen = [
            tuple(row)
            for row in connection.execute(
                """
                SELECT
                    id,
                    amap_poi_id,
                    source_provider,
                    source_ref,
                    coordinate_system,
                    needs_location_review
                FROM places
                ORDER BY id
                """
            ).fetchall()
        ]

    assert reopened.applied_versions == (1, 2)
    assert history_after_reopen == history_before_reopen
    assert migrated_state_after_reopen == migrated_state_before_reopen


def test_m2_read_write_api_remains_compatible_after_0001_upgrade(
    database_path: Path,
    tmp_path: Path,
    test_settings: Settings,
) -> None:
    migrations_dir = _prepare_0001_database(database_path, tmp_path)
    with existing_database_connection(database_path) as connection:
        _insert_trip_and_day(connection)
        _insert_legacy_place(
            connection,
            place_id=PLACE_ID,
            name="Reviewed manual navigation place",
            created_at=EARLY_TIMESTAMP,
            amap_poi_id=None,
            needs_location_review=0,
        )
        _insert_legacy_place(
            connection,
            place_id=SECOND_PLACE_ID,
            name="Unreviewed AMap place",
            created_at=MIDDLE_TIMESTAMP,
            amap_poi_id="POI-UNREVIEWED",
            needs_location_review=1,
        )
        _insert_item(
            connection,
            item_id=FIRST_ITEM_ID,
            place_id=PLACE_ID,
            position=0,
        )
        _insert_item(
            connection,
            item_id=SECOND_ITEM_ID,
            place_id=SECOND_PLACE_ID,
            position=1,
        )

    _upgrade_to_0002(database_path, migrations_dir)

    with TestClient(create_app(test_settings)) as client:
        current_trip = client.get("/api/trips/current")
        days = client.get(f"/api/trips/{TRIP_ID}/days")
        places = client.get("/api/places")
        reviewed_place = client.get(f"/api/places/{PLACE_ID}")
        itinerary = client.get(f"/api/days/{DAY_ID}/itinerary")
        detail = client.get(f"/api/itinerary-items/{FIRST_ITEM_ID}")
        created = client.post(
            f"/api/days/{DAY_ID}/itinerary-items",
            json={
                "id": NEW_ITEM_ID,
                "place_id": PLACE_ID,
                "title": "Created after 0002",
                "item_type": "place",
            },
        )
        updated = client.patch(
            f"/api/days/{DAY_ID}/itinerary-items/{NEW_ITEM_ID}",
            json={"title": "Updated after 0002"},
        )
        deleted = client.delete(
            f"/api/days/{DAY_ID}/itinerary-items/{NEW_ITEM_ID}"
        )

    assert current_trip.status_code == 200
    assert days.status_code == 200
    assert places.status_code == 200
    assert reviewed_place.status_code == 200
    assert itinerary.status_code == 200
    assert detail.status_code == 200
    assert created.status_code == 201
    assert updated.status_code == 200
    assert deleted.status_code == 200

    place_payloads = {place["id"]: place for place in places.json()}
    assert set(reviewed_place.json()) == PLACE_RESPONSE_FIELDS
    assert place_payloads[PLACE_ID]["needs_location_review"] is False
    assert place_payloads[PLACE_ID]["longitude"] == 102.7001
    assert place_payloads[PLACE_ID]["latitude"] == 25.0401
    assert place_payloads[SECOND_PLACE_ID]["needs_location_review"] is True
    assert set(detail.json()) == ITINERARY_ITEM_RESPONSE_FIELDS
    assert set(detail.json()["place"]) == PLACE_RESPONSE_FIELDS
    assert all(
        set(item) == ITINERARY_ITEM_RESPONSE_FIELDS
        for item in itinerary.json()["items"]
    )
    assert "source_provider" not in reviewed_place.text
    assert "source_ref" not in reviewed_place.text
    assert "source_fetched_at" not in reviewed_place.text
    assert "coordinate_system" not in reviewed_place.text
    assert set(created.json()["item"]) == ITINERARY_ITEM_RESPONSE_FIELDS
    assert updated.json()["item"]["title"] == "Updated after 0002"
    assert deleted.json()["item"] is None

    with existing_database_connection(database_path) as connection:
        metadata = _provider_rows(connection)
        remaining_ids = [
            str(row["id"])
            for row in connection.execute(
                """
                SELECT id
                FROM itinerary_items
                ORDER BY position, id
                """
            ).fetchall()
        ]

    assert metadata[PLACE_ID] == ("manual", None, None, "gcj02", 0)
    assert metadata[SECOND_PLACE_ID] == (
        "amap",
        "POI-UNREVIEWED",
        None,
        "unknown",
        1,
    )
    assert remaining_ids == [FIRST_ITEM_ID, SECOND_ITEM_ID]
