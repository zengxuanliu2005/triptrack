from __future__ import annotations

import sqlite3
from datetime import datetime, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory

import pytest

from app.config import (
    DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
    PRODUCTION_DATABASE_PATH,
)
from app.db.connection import (
    DatabaseUnavailableError,
    existing_database_connection,
)
from app.db.migrations import migrate_database
from app.db.queries import (
    LEGACY_ITINERARY_ITEM_COLUMNS_SQL,
    LEGACY_PLACE_COLUMNS_SQL,
)
from app.models.core import (
    DayRead,
    ItineraryItemRead,
    PlaceRead,
    TimestampedApiModel,
    TripRead,
)

TRIP_ID = "00000000-0000-4000-8000-000000000001"
DAY_ID = "00000000-0000-4000-8000-000000000002"
SECOND_DAY_ID = "00000000-0000-4000-8000-000000000003"
PLACE_ID = "00000000-0000-4000-8000-000000000004"
ITEM_ID = "00000000-0000-4000-8000-000000000005"
BUSINESS_TABLE_IDS = {
    "trips": TRIP_ID,
    "days": DAY_ID,
    "places": PLACE_ID,
    "itinerary_items": ITEM_ID,
}
INVALID_DATES = (
    "not-a-date",
    "2026-7-1",
    "2026-02-30",
    "2026-13-01",
    "",
)
INVALID_TIMESTAMPS = (
    "2026-07-30T12:00:00",
    "2026-07-30 12:00:00",
    "2026-07-30T12:00:00+08:00",
    "arbitrary-text",
)
INVALID_TIMESTAMP_HOURS = (
    "2026-07-30T24:00:00.000Z",
    "2026-07-30T24:59:59.999Z",
    "2026-07-30T25:00:00.000Z",
    "2026-07-30T99:00:00.000Z",
    "2026-07-30T2a:00:00.000Z",
    "2026-07-30T-1:00:00.000Z",
)
VALID_TIMESTAMP_HOUR_BOUNDARIES = (
    "2026-07-30T00:00:00.000Z",
    "2026-07-30T23:59:59.999Z",
)
MINIMUM_TIMESTAMP = "0001-01-01T00:00:00.000Z"
MAXIMUM_TIMESTAMP = "9999-12-31T23:59:59.999Z"
EARLIER_TIMESTAMP = "2026-07-30T12:00:00.123Z"
LATER_TIMESTAMP = "2026-07-30T12:01:00.456Z"
READ_MODEL_BY_TABLE: dict[str, type[TimestampedApiModel]] = {
    "trips": TripRead,
    "days": DayRead,
    "places": PlaceRead,
    "itinerary_items": ItineraryItemRead,
}
LEGACY_READ_COLUMNS_BY_TABLE = {
    "places": LEGACY_PLACE_COLUMNS_SQL,
    "itinerary_items": LEGACY_ITINERARY_ITEM_COLUMNS_SQL,
}


def _insert_trip(
    connection: sqlite3.Connection,
    *,
    trip_id: str = TRIP_ID,
    name: str = "Test trip",
    start_date: str = "2026-08-01",
    end_date: str = "2026-08-02",
) -> None:
    connection.execute(
        """
        INSERT INTO trips (
            id, name, start_date, end_date, timezone
        )
        VALUES (?, ?, ?, ?, 'Asia/Shanghai')
        """,
        (trip_id, name, start_date, end_date),
    )


def _insert_day(
    connection: sqlite3.Connection,
    *,
    day_id: str = DAY_ID,
    trip_id: str = TRIP_ID,
    date: str = "2026-08-01",
    position: int = 0,
) -> None:
    connection.execute(
        """
        INSERT INTO days (
            id, trip_id, date, title, position
        )
        VALUES (?, ?, ?, 'Test day', ?)
        """,
        (day_id, trip_id, date, position),
    )


def _insert_place(
    connection: sqlite3.Connection,
    *,
    place_id: str = PLACE_ID,
) -> None:
    connection.execute(
        """
        INSERT INTO places (id, name, type)
        VALUES (?, 'Test place', 'place')
        """,
        (place_id,),
    )


def _insert_item(
    connection: sqlite3.Connection,
    *,
    item_id: str = ITEM_ID,
    day_id: str = DAY_ID,
    place_id: str | None = PLACE_ID,
) -> None:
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
            status
        )
        VALUES (
            ?, ?, ?, 'Test item', 'place', 0,
            '09:00:00', '10:00:00', 60,
            'suggested', 'core', 'planned'
        )
        """,
        (item_id, day_id, place_id),
    )


def _insert_core_rows(connection: sqlite3.Connection) -> None:
    _insert_trip(connection)
    _insert_day(connection)
    _insert_place(connection)
    _insert_item(connection)


def _insert_business_row_with_timestamps(
    connection: sqlite3.Connection,
    *,
    table_name: str,
    created_at: str,
    updated_at: str,
) -> None:
    if table_name == "trips":
        connection.execute(
            """
            INSERT INTO trips (
                id,
                name,
                start_date,
                end_date,
                timezone,
                created_at,
                updated_at
            )
            VALUES (
                ?, 'Timestamp trip',
                '2026-07-30', '2026-07-30', 'Asia/Shanghai',
                ?, ?
            )
            """,
            (TRIP_ID, created_at, updated_at),
        )
        return

    if table_name == "days":
        _insert_trip(connection)
        connection.execute(
            """
            INSERT INTO days (
                id,
                trip_id,
                date,
                title,
                position,
                created_at,
                updated_at
            )
            VALUES (
                ?, ?, '2026-08-01', 'Timestamp day', 0, ?, ?
            )
            """,
            (DAY_ID, TRIP_ID, created_at, updated_at),
        )
        return

    if table_name == "places":
        connection.execute(
            """
            INSERT INTO places (
                id,
                name,
                type,
                created_at,
                updated_at
            )
            VALUES (?, 'Timestamp place', 'place', ?, ?)
            """,
            (PLACE_ID, created_at, updated_at),
        )
        return

    if table_name == "itinerary_items":
        _insert_trip(connection)
        _insert_day(connection)
        connection.execute(
            """
            INSERT INTO itinerary_items (
                id,
                day_id,
                title,
                item_type,
                position,
                created_at,
                updated_at
            )
            VALUES (?, ?, 'Timestamp item', 'task', 0, ?, ?)
            """,
            (ITEM_ID, DAY_ID, created_at, updated_at),
        )
        return

    raise ValueError(f"Unsupported business table: {table_name}")


def _decode_business_row(
    table_name: str,
    row: sqlite3.Row,
) -> TimestampedApiModel:
    data = dict(row)
    if table_name == "itinerary_items":
        data["place"] = None
    return READ_MODEL_BY_TABLE[table_name].model_validate(data)


def test_connection_enables_required_sqlite_pragmas(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        foreign_keys = connection.execute(
            "PRAGMA foreign_keys"
        ).fetchone()[0]
        journal_mode = connection.execute(
            "PRAGMA journal_mode"
        ).fetchone()[0]
        busy_timeout = connection.execute(
            "PRAGMA busy_timeout"
        ).fetchone()[0]

    assert foreign_keys == 1
    assert str(journal_mode).casefold() == "wal"
    assert busy_timeout == DEFAULT_DATABASE_BUSY_TIMEOUT_MS


def test_existing_database_connection_never_creates_a_missing_file(
    tmp_path: Path,
) -> None:
    database_path = tmp_path / "missing" / "travel.db"

    with (
        pytest.raises(DatabaseUnavailableError),
        existing_database_connection(database_path),
    ):
        pytest.fail("a missing database must not be opened")

    assert not database_path.exists()
    assert not database_path.parent.exists()


def test_migration_creates_a_missing_database_directory(
    tmp_path: Path,
) -> None:
    database_path = tmp_path / "nested" / "data" / "travel.db"

    migrate_database(database_path, require_temporary=True)

    assert database_path.is_file()


def test_test_migration_rejects_the_production_database_path() -> None:
    with pytest.raises(ValueError, match="must never target"):
        migrate_database(
            PRODUCTION_DATABASE_PATH,
            require_temporary=True,
        )


def test_two_temporary_databases_do_not_share_data(tmp_path: Path) -> None:
    first_path = tmp_path / "first" / "travel.db"
    second_path = tmp_path / "second" / "travel.db"
    migrate_database(first_path, require_temporary=True)
    migrate_database(second_path, require_temporary=True)

    with existing_database_connection(first_path) as connection:
        _insert_trip(connection)

    with existing_database_connection(second_path) as connection:
        count = connection.execute(
            "SELECT count(*) FROM trips"
        ).fetchone()[0]

    assert count == 0


def test_temporary_database_directory_can_be_cleaned(
    tmp_path: Path,
) -> None:
    with TemporaryDirectory(dir=tmp_path) as temporary_directory:
        database_path = Path(temporary_directory) / "travel.db"
        migrate_database(database_path, require_temporary=True)
        assert database_path.is_file()

    assert not Path(temporary_directory).exists()


@pytest.mark.parametrize(
    ("name", "start_date", "end_date"),
    [
        ("", "2026-08-01", "2026-08-02"),
        ("Test trip", "2026-08-03", "2026-08-02"),
        *(
            ("Test trip", invalid_date, "2026-08-02")
            for invalid_date in INVALID_DATES
        ),
        *(
            ("Test trip", "2026-08-01", invalid_date)
            for invalid_date in INVALID_DATES
        ),
    ],
)
def test_trip_constraints_reject_invalid_values(
    migrated_database: Path,
    name: str,
    start_date: str,
    end_date: str,
) -> None:
    with (
        existing_database_connection(migrated_database) as connection,
        pytest.raises(sqlite3.IntegrityError),
    ):
        _insert_trip(
            connection,
            name=name,
            start_date=start_date,
            end_date=end_date,
        )


@pytest.mark.parametrize("invalid_date", INVALID_DATES)
def test_day_rejects_noncanonical_or_invalid_dates(
    migrated_database: Path,
    invalid_date: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        with pytest.raises(sqlite3.IntegrityError):
            _insert_day(connection, date=invalid_date)


def test_day_requires_unique_date_and_position_within_trip(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)

        with pytest.raises(sqlite3.IntegrityError):
            _insert_day(
                connection,
                day_id=SECOND_DAY_ID,
                date="2026-08-01",
                position=1,
            )

        with pytest.raises(sqlite3.IntegrityError):
            _insert_day(
                connection,
                day_id=SECOND_DAY_ID,
                date="2026-08-02",
                position=0,
            )


def test_foreign_keys_reject_orphan_days_and_items(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        with pytest.raises(sqlite3.IntegrityError):
            _insert_day(connection)

        _insert_trip(connection)
        _insert_day(connection)
        with pytest.raises(sqlite3.IntegrityError):
            _insert_item(connection, place_id=None, day_id=SECOND_DAY_ID)


@pytest.mark.parametrize(
    ("longitude", "latitude"),
    [
        (100.0, None),
        (None, 25.0),
        (180.1, 25.0),
        (-180.1, 25.0),
        (100.0, 90.1),
        (100.0, -90.1),
    ],
)
def test_place_coordinate_constraints(
    migrated_database: Path,
    longitude: float | None,
    latitude: float | None,
) -> None:
    with (
        existing_database_connection(migrated_database) as connection,
        pytest.raises(sqlite3.IntegrityError),
    ):
        connection.execute(
            """
            INSERT INTO places (
                id, name, type, longitude, latitude
            )
            VALUES (?, 'Coordinate test', 'place', ?, ?)
            """,
            (PLACE_ID, longitude, latitude),
        )


def test_place_location_review_defaults_to_true(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_place(connection)
        review_value = connection.execute(
            """
            SELECT needs_location_review
            FROM places
            WHERE id = ?
            """,
            (PLACE_ID,),
        ).fetchone()[0]

    assert review_value == 1


@pytest.mark.parametrize(
    ("column", "value"),
    [
        ("position", -1),
        ("duration_minutes", -1),
        ("actual_duration_minutes", -1),
        ("rating", 0),
        ("rating", 6),
        ("time_mode", "unknown"),
        ("priority", "unknown"),
        ("status", "unknown"),
    ],
)
def test_itinerary_item_constraints_reject_invalid_values(
    migrated_database: Path,
    column: str,
    value: int | str,
) -> None:
    values: dict[str, int | str | None] = {
        "position": 0,
        "duration_minutes": 30,
        "actual_duration_minutes": None,
        "rating": None,
        "time_mode": "flexible",
        "priority": "core",
        "status": "planned",
    }
    values[column] = value

    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        sql = """
            INSERT INTO itinerary_items (
                id,
                day_id,
                title,
                item_type,
                position,
                duration_minutes,
                actual_duration_minutes,
                rating,
                time_mode,
                priority,
                status
            )
            VALUES (
                ?, ?, 'Invalid item', 'task', ?, ?, ?, ?, ?, ?, ?
            )
        """
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                sql,
                (
                    ITEM_ID,
                    DAY_ID,
                    values["position"],
                    values["duration_minutes"],
                    values["actual_duration_minutes"],
                    values["rating"],
                    values["time_mode"],
                    values["priority"],
                    values["status"],
                ),
            )


def test_itinerary_item_rejects_reversed_planned_times(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                """
                INSERT INTO itinerary_items (
                    id,
                    day_id,
                    title,
                    item_type,
                    position,
                    planned_start,
                    planned_end
                )
                VALUES (
                    ?, ?, 'Invalid times', 'task', 0,
                    '11:00:00', '10:00:00'
                )
                """,
                (ITEM_ID, DAY_ID),
            )


@pytest.mark.parametrize(
    "planned_time",
    [
        "09:00:0a",
        "9:00:00",
        "24:00:00",
        "25:00:00",
        "09:60:00",
        "12:60:00",
        "09:00",
        "not-a-time",
        "",
    ],
)
@pytest.mark.parametrize("column_name", ["planned_start", "planned_end"])
def test_itinerary_item_rejects_invalid_planned_times(
    migrated_database: Path,
    planned_time: str,
    column_name: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                f"""
                INSERT INTO itinerary_items (
                    id,
                    day_id,
                    title,
                    item_type,
                    position,
                    {column_name}
                )
                VALUES (?, ?, 'Invalid time', 'task', 0, ?)
                """,
                (ITEM_ID, DAY_ID, planned_time),
            )


def test_canonical_dates_and_times_are_accepted(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(
            connection,
            start_date="2026-07-31",
            end_date="2026-07-31",
        )
        _insert_day(connection, date="2026-07-31")
        _insert_item(connection, place_id=None)

        row = connection.execute(
            """
            SELECT planned_start, planned_end
            FROM itinerary_items
            WHERE id = ?
            """,
            (ITEM_ID,),
        ).fetchone()

    assert row is not None
    assert tuple(row) == ("09:00:00", "10:00:00")


def test_item_without_a_place_is_allowed(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        _insert_item(connection, place_id=None)
        place_id = connection.execute(
            """
            SELECT place_id
            FROM itinerary_items
            WHERE id = ?
            """,
            (ITEM_ID,),
        ).fetchone()[0]

    assert place_id is None


def test_deleting_an_item_does_not_delete_its_place(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        _insert_place(connection)
        _insert_item(connection)

        connection.execute(
            "DELETE FROM itinerary_items WHERE id = ?",
            (ITEM_ID,),
        )
        place_count = connection.execute(
            "SELECT count(*) FROM places WHERE id = ?",
            (PLACE_ID,),
        ).fetchone()[0]

    assert place_count == 1


def test_referenced_place_cannot_be_deleted(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        _insert_place(connection)
        _insert_item(connection)

        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                "DELETE FROM places WHERE id = ?",
                (PLACE_ID,),
            )


def test_deleting_a_day_cascades_items_but_preserves_places(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        _insert_place(connection)
        _insert_item(connection)

        connection.execute("DELETE FROM days WHERE id = ?", (DAY_ID,))
        item_count = connection.execute(
            "SELECT count(*) FROM itinerary_items"
        ).fetchone()[0]
        place_count = connection.execute(
            "SELECT count(*) FROM places"
        ).fetchone()[0]

    assert item_count == 0
    assert place_count == 1


def test_deleting_a_trip_cascades_days_and_items_but_preserves_places(
    migrated_database: Path,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_trip(connection)
        _insert_day(connection)
        _insert_place(connection)
        _insert_item(connection)

        connection.execute("DELETE FROM trips WHERE id = ?", (TRIP_ID,))
        day_count = connection.execute(
            "SELECT count(*) FROM days"
        ).fetchone()[0]
        item_count = connection.execute(
            "SELECT count(*) FROM itinerary_items"
        ).fetchone()[0]
        place_count = connection.execute(
            "SELECT count(*) FROM places"
        ).fetchone()[0]

    assert day_count == 0
    assert item_count == 0
    assert place_count == 1


@pytest.mark.parametrize(
    "table_name",
    ["trips", "days", "places", "itinerary_items"],
)
def test_created_and_updated_timestamps_default_to_aware_utc(
    migrated_database: Path,
    table_name: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_core_rows(connection)
        columns = LEGACY_READ_COLUMNS_BY_TABLE.get(table_name, "*")
        row = connection.execute(
            f"SELECT {columns} FROM {table_name} LIMIT 1"
        ).fetchone()

    assert row is not None
    model = _decode_business_row(table_name, row)
    for column_name in ("created_at", "updated_at"):
        raw_value = str(row[column_name])
        parsed_value = getattr(model, column_name)
        assert len(raw_value) == 24
        assert raw_value.endswith("Z")
        assert isinstance(parsed_value, datetime)
        assert parsed_value.utcoffset() == timedelta(0)


@pytest.mark.parametrize(
    "table_name",
    ["trips", "days", "places", "itinerary_items"],
)
@pytest.mark.parametrize("column_name", ["created_at", "updated_at"])
@pytest.mark.parametrize("timestamp", INVALID_TIMESTAMP_HOURS)
def test_business_table_inserts_reject_invalid_timestamp_hours(
    migrated_database: Path,
    table_name: str,
    column_name: str,
    timestamp: str,
) -> None:
    created_at = timestamp if column_name == "created_at" else MINIMUM_TIMESTAMP
    updated_at = timestamp if column_name == "updated_at" else MAXIMUM_TIMESTAMP

    with (
        existing_database_connection(migrated_database) as connection,
        pytest.raises(sqlite3.IntegrityError),
    ):
        _insert_business_row_with_timestamps(
            connection,
            table_name=table_name,
            created_at=created_at,
            updated_at=updated_at,
        )


@pytest.mark.parametrize(
    "table_name",
    ["trips", "days", "places", "itinerary_items"],
)
@pytest.mark.parametrize("column_name", ["created_at", "updated_at"])
@pytest.mark.parametrize("timestamp", INVALID_TIMESTAMP_HOURS[:2])
def test_business_table_updates_reject_hour_24_timestamps(
    migrated_database: Path,
    table_name: str,
    column_name: str,
    timestamp: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_business_row_with_timestamps(
            connection,
            table_name=table_name,
            created_at=MINIMUM_TIMESTAMP,
            updated_at=MAXIMUM_TIMESTAMP,
        )
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                f"""
                UPDATE {table_name}
                SET {column_name} = ?
                WHERE id = ?
                """,
                (timestamp, BUSINESS_TABLE_IDS[table_name]),
            )


@pytest.mark.parametrize(
    "table_name",
    ["trips", "days", "places", "itinerary_items"],
)
@pytest.mark.parametrize(
    "timestamp",
    VALID_TIMESTAMP_HOUR_BOUNDARIES,
)
def test_business_tables_accept_timestamp_hour_boundaries(
    migrated_database: Path,
    table_name: str,
    timestamp: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_business_row_with_timestamps(
            connection,
            table_name=table_name,
            created_at=timestamp,
            updated_at=timestamp,
        )
        columns = LEGACY_READ_COLUMNS_BY_TABLE.get(table_name, "*")
        row = connection.execute(
            f"SELECT {columns} FROM {table_name} WHERE id = ?",
            (BUSINESS_TABLE_IDS[table_name],),
        ).fetchone()

    assert row is not None
    model = _decode_business_row(table_name, row)
    assert row["created_at"] == timestamp
    assert row["updated_at"] == timestamp
    assert model.created_at.utcoffset() == timedelta(0)
    assert model.updated_at.utcoffset() == timedelta(0)


@pytest.mark.parametrize("timestamp", INVALID_TIMESTAMPS)
def test_trip_insert_rejects_noncanonical_timestamps(
    migrated_database: Path,
    timestamp: str,
) -> None:
    with (
        existing_database_connection(migrated_database) as connection,
        pytest.raises(sqlite3.IntegrityError),
    ):
        connection.execute(
            """
            INSERT INTO trips (
                id,
                name,
                start_date,
                end_date,
                timezone,
                created_at,
                updated_at
            )
            VALUES (
                ?, 'Invalid timestamp trip',
                '2026-07-31', '2026-07-31', 'Asia/Shanghai',
                ?, ?
            )
            """,
            (TRIP_ID, timestamp, timestamp),
        )


@pytest.mark.parametrize(
    "table_name",
    ["trips", "days", "places", "itinerary_items"],
)
@pytest.mark.parametrize("column_name", ["created_at", "updated_at"])
@pytest.mark.parametrize("timestamp", INVALID_TIMESTAMPS)
def test_business_tables_reject_noncanonical_timestamp_updates(
    migrated_database: Path,
    table_name: str,
    column_name: str,
    timestamp: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_core_rows(connection)
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                f"""
                UPDATE {table_name}
                SET {column_name} = ?
                WHERE id = ?
                """,
                (timestamp, BUSINESS_TABLE_IDS[table_name]),
            )


@pytest.mark.parametrize(
    "table_name",
    ["trips", "days", "places", "itinerary_items"],
)
def test_business_tables_accept_canonical_timestamp_updates(
    migrated_database: Path,
    table_name: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_core_rows(connection)
        connection.execute(
            f"""
            UPDATE {table_name}
            SET created_at = ?, updated_at = ?
            WHERE id = ?
            """,
            (
                EARLIER_TIMESTAMP,
                LATER_TIMESTAMP,
                BUSINESS_TABLE_IDS[table_name],
            ),
        )
        row = connection.execute(
            f"""
            SELECT created_at, updated_at
            FROM {table_name}
            WHERE id = ?
            """,
            (BUSINESS_TABLE_IDS[table_name],),
        ).fetchone()

    assert row is not None
    assert tuple(row) == (EARLIER_TIMESTAMP, LATER_TIMESTAMP)


@pytest.mark.parametrize(
    "table_name",
    ["trips", "days", "places", "itinerary_items"],
)
def test_updated_at_cannot_precede_created_at(
    migrated_database: Path,
    table_name: str,
) -> None:
    with existing_database_connection(migrated_database) as connection:
        _insert_core_rows(connection)
        with pytest.raises(sqlite3.IntegrityError):
            connection.execute(
                f"""
                UPDATE {table_name}
                SET created_at = ?, updated_at = ?
                WHERE id = ?
                """,
                (
                    LATER_TIMESTAMP,
                    EARLIER_TIMESTAMP,
                    BUSINESS_TABLE_IDS[table_name],
                ),
            )
