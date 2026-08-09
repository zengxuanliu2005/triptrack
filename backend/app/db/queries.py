from __future__ import annotations

import sqlite3
from collections.abc import Callable, Iterator, Sequence
from contextlib import contextmanager
from pathlib import Path
from typing import Any
from uuid import UUID

from pydantic import ValidationError

from app.config import DEFAULT_DATABASE_BUSY_TIMEOUT_MS
from app.db.connection import (
    DatabaseDataIntegrityError,
    DatabaseUnavailableError,
    existing_database_connection,
)
from app.models.core import (
    DayItineraryRead,
    DayRead,
    ItineraryItemRead,
    PlaceRead,
    TripRead,
)

LEGACY_PLACE_COLUMNS_SQL = ", ".join(
    (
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
)
LEGACY_ITINERARY_ITEM_COLUMNS_SQL = ", ".join(
    (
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
)


def _row_data(row: sqlite3.Row) -> dict[str, Any]:
    return dict(row)


def _place_models(rows: Sequence[sqlite3.Row]) -> dict[str, PlaceRead]:
    return {
        str(row["id"]): PlaceRead.model_validate(_row_data(row))
        for row in rows
    }


def _item_models(
    item_rows: Sequence[sqlite3.Row],
    places_by_id: dict[str, PlaceRead],
) -> list[ItineraryItemRead]:
    items: list[ItineraryItemRead] = []
    for row in item_rows:
        data = _row_data(row)
        place_id = data["place_id"]
        data["place"] = (
            places_by_id.get(str(place_id))
            if place_id is not None
            else None
        )
        items.append(ItineraryItemRead.model_validate(data))
    return items


def _load_places_for_items(
    connection: sqlite3.Connection,
    item_rows: Sequence[sqlite3.Row],
) -> dict[str, PlaceRead]:
    place_ids = sorted(
        {
            str(row["place_id"])
            for row in item_rows
            if row["place_id"] is not None
        }
    )
    if not place_ids:
        return {}

    placeholders = ", ".join("?" for _ in place_ids)
    rows = connection.execute(
        f"""
        SELECT {LEGACY_PLACE_COLUMNS_SQL}
        FROM places
        WHERE id IN ({placeholders})
        """,
        place_ids,
    ).fetchall()
    return _place_models(rows)


@contextmanager
def _read_snapshot(
    connection: sqlite3.Connection,
) -> Iterator[None]:
    """Keep the related SELECTs for one response on one SQLite snapshot."""

    try:
        connection.execute("BEGIN DEFERRED")
        yield
        connection.commit()
    except BaseException:
        if connection.in_transaction:
            connection.rollback()
        raise


def _read[Result](
    database_path: Path,
    busy_timeout_ms: int,
    operation: Callable[[sqlite3.Connection], Result],
) -> Result:
    try:
        with existing_database_connection(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
        ) as connection:
            return operation(connection)
    except ValidationError as error:
        raise DatabaseDataIntegrityError(
            "Persisted itinerary data could not be decoded safely."
        ) from error
    except DatabaseUnavailableError:
        raise
    except (OSError, sqlite3.Error) as error:
        raise DatabaseUnavailableError(
            "The database is currently unavailable."
        ) from error


def list_trips(
    database_path: Path,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> list[TripRead]:
    def operation(connection: sqlite3.Connection) -> list[TripRead]:
        rows = connection.execute(
            """
            SELECT *
            FROM trips
            ORDER BY start_date, end_date, id
            """
        ).fetchall()
        return [
            TripRead.model_validate(_row_data(row))
            for row in rows
        ]

    return _read(database_path, busy_timeout_ms, operation)


def get_trip(
    database_path: Path,
    trip_id: UUID,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> TripRead | None:
    def operation(connection: sqlite3.Connection) -> TripRead | None:
        row = connection.execute(
            "SELECT * FROM trips WHERE id = ?",
            (str(trip_id),),
        ).fetchone()
        return (
            TripRead.model_validate(_row_data(row))
            if row is not None
            else None
        )

    return _read(database_path, busy_timeout_ms, operation)


def get_trip_days(
    database_path: Path,
    trip_id: UUID,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> list[DayRead] | None:
    def operation(
        connection: sqlite3.Connection,
    ) -> list[DayRead] | None:
        with _read_snapshot(connection):
            trip_row = connection.execute(
                "SELECT * FROM trips WHERE id = ?",
                (str(trip_id),),
            ).fetchone()
            if trip_row is None:
                return None
            TripRead.model_validate(_row_data(trip_row))

            rows = connection.execute(
                """
                SELECT *
                FROM days
                WHERE trip_id = ?
                ORDER BY position, date, id
                """,
                (str(trip_id),),
            ).fetchall()
            return [
                DayRead.model_validate(_row_data(row))
                for row in rows
            ]

    return _read(database_path, busy_timeout_ms, operation)


def get_day(
    database_path: Path,
    day_id: UUID,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> DayRead | None:
    def operation(connection: sqlite3.Connection) -> DayRead | None:
        row = connection.execute(
            "SELECT * FROM days WHERE id = ?",
            (str(day_id),),
        ).fetchone()
        return (
            DayRead.model_validate(_row_data(row))
            if row is not None
            else None
        )

    return _read(database_path, busy_timeout_ms, operation)


def get_day_itinerary(
    database_path: Path,
    day_id: UUID,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> DayItineraryRead | None:
    def operation(
        connection: sqlite3.Connection,
    ) -> DayItineraryRead | None:
        with _read_snapshot(connection):
            day_row = connection.execute(
                "SELECT * FROM days WHERE id = ?",
                (str(day_id),),
            ).fetchone()
            if day_row is None:
                return None

            item_rows = connection.execute(
                f"""
                SELECT {LEGACY_ITINERARY_ITEM_COLUMNS_SQL}
                FROM itinerary_items
                WHERE day_id = ?
                ORDER BY position, id
                """,
                (str(day_id),),
            ).fetchall()
            day = DayRead.model_validate(_row_data(day_row))
            items = _item_models(
                item_rows,
                _load_places_for_items(connection, item_rows),
            )
            return DayItineraryRead(
                day=day,
                order_version=day.order_version,
                items=items,
            )

    return _read(database_path, busy_timeout_ms, operation)


def list_places(
    database_path: Path,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> list[PlaceRead]:
    def operation(connection: sqlite3.Connection) -> list[PlaceRead]:
        rows = connection.execute(
            f"""
            SELECT {LEGACY_PLACE_COLUMNS_SQL}
            FROM places
            ORDER BY name, id
            """
        ).fetchall()
        return list(_place_models(rows).values())

    return _read(database_path, busy_timeout_ms, operation)


def get_place(
    database_path: Path,
    place_id: UUID,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> PlaceRead | None:
    def operation(connection: sqlite3.Connection) -> PlaceRead | None:
        row = connection.execute(
            f"SELECT {LEGACY_PLACE_COLUMNS_SQL} FROM places WHERE id = ?",
            (str(place_id),),
        ).fetchone()
        return (
            PlaceRead.model_validate(_row_data(row))
            if row is not None
            else None
        )

    return _read(database_path, busy_timeout_ms, operation)


def get_itinerary_item(
    database_path: Path,
    item_id: UUID,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> ItineraryItemRead | None:
    def operation(
        connection: sqlite3.Connection,
    ) -> ItineraryItemRead | None:
        with _read_snapshot(connection):
            row = connection.execute(
                f"""
                SELECT {LEGACY_ITINERARY_ITEM_COLUMNS_SQL}
                FROM itinerary_items
                WHERE id = ?
                """,
                (str(item_id),),
            ).fetchone()
            if row is None:
                return None

            places = _load_places_for_items(connection, (row,))
            return _item_models((row,), places)[0]

    return _read(database_path, busy_timeout_ms, operation)
