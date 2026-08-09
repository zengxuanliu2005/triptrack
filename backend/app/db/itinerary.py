from __future__ import annotations

import sqlite3
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import time
from enum import StrEnum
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
from app.db.queries import (
    LEGACY_ITINERARY_ITEM_COLUMNS_SQL,
    LEGACY_PLACE_COLUMNS_SQL,
)
from app.models.core import (
    DayItineraryRead,
    DayRead,
    ItineraryItemRead,
    ItineraryStatus,
    PlaceRead,
)
from app.models.itinerary import (
    ItineraryItemCreate,
    ItineraryItemEditableValues,
    ItineraryItemUpdate,
)

EDITABLE_COLUMNS = frozenset(
    {
        "place_id",
        "title",
        "item_type",
        "planned_start",
        "planned_end",
        "duration_minutes",
        "time_mode",
        "priority",
        "description",
        "user_note",
    }
)
CANONICAL_NOW_SQL = "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')"
MONOTONIC_UPDATED_AT_SQL = f"max(updated_at, {CANONICAL_NOW_SQL})"


class ItineraryMutationNotFoundError(RuntimeError):
    def __init__(self, resource_name: str) -> None:
        super().__init__(resource_name)
        self.resource_name = resource_name


class ItineraryMutationConflictError(RuntimeError):
    """Raised when a stable create id is reused for different content."""


class ItineraryMutationInputError(RuntimeError):
    def __init__(self, details: list[dict[str, str]]) -> None:
        super().__init__("The mutation contains invalid values.")
        self.details = details


@dataclass(frozen=True, slots=True)
class ItineraryMutationResult:
    item: ItineraryItemRead | None
    itinerary: DayItineraryRead
    replayed: bool = False


def _row_data(row: sqlite3.Row) -> dict[str, Any]:
    return dict(row)


def _persisted_uuid(value: object) -> UUID:
    try:
        return UUID(str(value))
    except ValueError as error:
        raise DatabaseDataIntegrityError(
            "A persisted itinerary identifier could not be decoded safely."
        ) from error


def _place_models(rows: Sequence[sqlite3.Row]) -> dict[str, PlaceRead]:
    return {
        str(row["id"]): PlaceRead.model_validate(_row_data(row))
        for row in rows
    }


def _load_day_itinerary(
    connection: sqlite3.Connection,
    day_id: UUID,
) -> DayItineraryRead:
    day_row = connection.execute(
        "SELECT * FROM days WHERE id = ?",
        (str(day_id),),
    ).fetchone()
    if day_row is None:
        raise ItineraryMutationNotFoundError("Day")

    item_rows = connection.execute(
        f"""
        SELECT {LEGACY_ITINERARY_ITEM_COLUMNS_SQL}
        FROM itinerary_items
        WHERE day_id = ?
        ORDER BY position, id
        """,
        (str(day_id),),
    ).fetchall()
    place_ids = sorted(
        {
            str(row["place_id"])
            for row in item_rows
            if row["place_id"] is not None
        }
    )
    places_by_id: dict[str, PlaceRead] = {}
    if place_ids:
        placeholders = ", ".join("?" for _ in place_ids)
        place_rows = connection.execute(
            f"""
            SELECT {LEGACY_PLACE_COLUMNS_SQL}
            FROM places
            WHERE id IN ({placeholders})
            """,
            place_ids,
        ).fetchall()
        places_by_id = _place_models(place_rows)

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

    day = DayRead.model_validate(_row_data(day_row))
    return DayItineraryRead(
        day=day,
        order_version=day.order_version,
        items=items,
    )


def _find_item(
    itinerary: DayItineraryRead,
    item_id: UUID,
) -> ItineraryItemRead | None:
    return next(
        (item for item in itinerary.items if item.id == item_id),
        None,
    )


def _place_exists(connection: sqlite3.Connection, place_id: UUID) -> bool:
    row = connection.execute(
        "SELECT 1 FROM places WHERE id = ?",
        (str(place_id),),
    ).fetchone()
    return row is not None


def _normalize_positions(
    connection: sqlite3.Connection,
    day_id: UUID,
) -> None:
    rows = connection.execute(
        """
        SELECT id, position
        FROM itinerary_items
        WHERE day_id = ?
        ORDER BY position, id
        """,
        (str(day_id),),
    ).fetchall()
    positions = [int(row["position"]) for row in rows]
    if positions == list(range(len(rows))):
        return

    highest_position = max(positions, default=-1)
    temporary_start = highest_position + len(rows) + 1
    for offset, row in enumerate(rows):
        connection.execute(
            f"""
            UPDATE itinerary_items
            SET position = ?, updated_at = {MONOTONIC_UPDATED_AT_SQL}
            WHERE id = ?
            """,
            (temporary_start + offset, str(row["id"])),
        )
    for position, row in enumerate(rows):
        connection.execute(
            f"""
            UPDATE itinerary_items
            SET position = ?, updated_at = {MONOTONIC_UPDATED_AT_SQL}
            WHERE id = ?
            """,
            (position, str(row["id"])),
        )


def _increment_order_version(
    connection: sqlite3.Connection,
    day_id: UUID,
) -> None:
    cursor = connection.execute(
        f"""
        UPDATE days
        SET
            order_version = order_version + 1,
            updated_at = {MONOTONIC_UPDATED_AT_SQL}
        WHERE id = ?
        """,
        (str(day_id),),
    )
    if cursor.rowcount != 1:
        raise ItineraryMutationNotFoundError("Day")


def _database_value(value: object) -> object:
    if isinstance(value, UUID):
        return str(value)
    if isinstance(value, time):
        return value.isoformat(timespec="seconds")
    if isinstance(value, StrEnum):
        return value.value
    return value


def _editable_values(item: ItineraryItemRead) -> ItineraryItemEditableValues:
    return ItineraryItemEditableValues(
        place_id=item.place_id,
        title=item.title,
        item_type=item.item_type,
        planned_start=item.planned_start,
        planned_end=item.planned_end,
        duration_minutes=item.duration_minutes,
        time_mode=item.time_mode,
        priority=item.priority,
        description=item.description,
        user_note=item.user_note,
    )


def _validation_details(error: ValidationError) -> list[dict[str, str]]:
    details: list[dict[str, str]] = []
    for issue in error.errors():
        location = ".".join(str(part) for part in issue.get("loc", ()))
        field = f"body.{location}" if location else "body"
        details.append(
            {
                "field": field,
                "message": str(issue.get("msg", "Invalid value")),
                "type": str(issue.get("type", "validation_error")),
            }
        )
    return details


def _merged_editable_values(
    current: ItineraryItemRead,
    update: ItineraryItemUpdate,
) -> ItineraryItemEditableValues:
    data = _editable_values(current).model_dump()
    data.update(update.model_dump(exclude_unset=True))
    try:
        return ItineraryItemEditableValues.model_validate(data)
    except (ValidationError, ValueError) as error:
        raise ItineraryMutationInputError(
            _validation_details(error)
        ) from error


def _create_matches_existing(
    existing: ItineraryItemRead,
    day_id: UUID,
    create: ItineraryItemCreate,
) -> bool:
    return (
        existing.day_id == day_id
        and _editable_values(existing)
        == ItineraryItemEditableValues.model_validate(
            create.model_dump(exclude={"id"})
        )
        and existing.status is ItineraryStatus.PLANNED
        and existing.rating is None
        and existing.skip_reason is None
        and existing.actual_duration_minutes is None
    )


def _write[Result](
    database_path: Path,
    busy_timeout_ms: int,
    operation: Callable[[sqlite3.Connection], Result],
) -> Result:
    try:
        with existing_database_connection(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
        ) as connection:
            try:
                connection.execute("BEGIN IMMEDIATE")
                result = operation(connection)
                connection.commit()
                return result
            except BaseException:
                if connection.in_transaction:
                    connection.rollback()
                raise
    except (
        ItineraryMutationConflictError,
        ItineraryMutationInputError,
        ItineraryMutationNotFoundError,
    ):
        raise
    except ValidationError as error:
        raise DatabaseDataIntegrityError(
            "Persisted itinerary data could not be decoded safely."
        ) from error
    except DatabaseUnavailableError:
        raise
    except sqlite3.IntegrityError as error:
        raise DatabaseDataIntegrityError(
            "The itinerary mutation violated stored data constraints."
        ) from error
    except (OSError, sqlite3.Error) as error:
        raise DatabaseUnavailableError(
            "The database is currently unavailable."
        ) from error


def create_itinerary_item(
    database_path: Path,
    day_id: UUID,
    create: ItineraryItemCreate,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> ItineraryMutationResult:
    def operation(
        connection: sqlite3.Connection,
    ) -> ItineraryMutationResult:
        itinerary = _load_day_itinerary(connection, day_id)
        existing = connection.execute(
            "SELECT id, day_id FROM itinerary_items WHERE id = ?",
            (str(create.id),),
        ).fetchone()
        if existing is not None:
            existing_item_id = _persisted_uuid(existing["id"])
            existing_day_id = _persisted_uuid(existing["day_id"])
            existing_itinerary = _load_day_itinerary(
                connection,
                existing_day_id,
            )
            existing_item = _find_item(existing_itinerary, existing_item_id)
            if (
                existing_item is not None
                and _create_matches_existing(existing_item, day_id, create)
            ):
                return ItineraryMutationResult(
                    item=existing_item,
                    itinerary=existing_itinerary,
                    replayed=True,
                )
            raise ItineraryMutationConflictError(
                "An itinerary item with this id already exists with different "
                "content."
            )

        if create.place_id is not None and not _place_exists(
            connection,
            create.place_id,
        ):
            raise ItineraryMutationNotFoundError("Place")

        _normalize_positions(connection, day_id)
        position = len(itinerary.items)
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
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'planned', ?, ?)
            """,
            (
                str(create.id),
                str(day_id),
                _database_value(create.place_id),
                create.title,
                create.item_type,
                position,
                _database_value(create.planned_start),
                _database_value(create.planned_end),
                create.duration_minutes,
                create.time_mode.value,
                create.priority.value,
                create.description,
                create.user_note,
            ),
        )
        _increment_order_version(connection, day_id)
        saved_itinerary = _load_day_itinerary(connection, day_id)
        saved_item = _find_item(saved_itinerary, create.id)
        if saved_item is None:
            raise DatabaseDataIntegrityError(
                "The created itinerary item could not be read safely."
            )
        return ItineraryMutationResult(
            item=saved_item,
            itinerary=saved_itinerary,
        )

    return _write(database_path, busy_timeout_ms, operation)


def update_itinerary_item(
    database_path: Path,
    day_id: UUID,
    item_id: UUID,
    update: ItineraryItemUpdate,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> ItineraryMutationResult:
    def operation(
        connection: sqlite3.Connection,
    ) -> ItineraryMutationResult:
        itinerary = _load_day_itinerary(connection, day_id)
        current = _find_item(itinerary, item_id)
        if current is None:
            raise ItineraryMutationNotFoundError("Itinerary item")

        values = _merged_editable_values(current, update)
        if values.place_id is not None and not _place_exists(
            connection,
            values.place_id,
        ):
            raise ItineraryMutationNotFoundError("Place")

        if values == _editable_values(current):
            return ItineraryMutationResult(
                item=current,
                itinerary=itinerary,
            )

        columns = sorted(update.model_fields_set)
        if not columns or not set(columns).issubset(EDITABLE_COLUMNS):
            raise ItineraryMutationInputError(
                [
                    {
                        "field": "body",
                        "message": "At least one editable field is required.",
                        "type": "value_error",
                    }
                ]
            )
        assignments = ", ".join(f"{column} = ?" for column in columns)
        parameters = [
            _database_value(getattr(values, column))
            for column in columns
        ]
        parameters.append(str(item_id))
        connection.execute(
            f"""
            UPDATE itinerary_items
            SET {assignments}, updated_at = {MONOTONIC_UPDATED_AT_SQL}
            WHERE id = ?
            """,
            parameters,
        )

        saved_itinerary = _load_day_itinerary(connection, day_id)
        saved_item = _find_item(saved_itinerary, item_id)
        if saved_item is None:
            raise DatabaseDataIntegrityError(
                "The updated itinerary item could not be read safely."
            )
        return ItineraryMutationResult(
            item=saved_item,
            itinerary=saved_itinerary,
        )

    return _write(database_path, busy_timeout_ms, operation)


def delete_itinerary_item(
    database_path: Path,
    day_id: UUID,
    item_id: UUID,
    *,
    busy_timeout_ms: int = DEFAULT_DATABASE_BUSY_TIMEOUT_MS,
) -> ItineraryMutationResult:
    def operation(
        connection: sqlite3.Connection,
    ) -> ItineraryMutationResult:
        itinerary = _load_day_itinerary(connection, day_id)
        if _find_item(itinerary, item_id) is None:
            raise ItineraryMutationNotFoundError("Itinerary item")

        connection.execute(
            "DELETE FROM itinerary_items WHERE id = ?",
            (str(item_id),),
        )
        _normalize_positions(connection, day_id)
        _increment_order_version(connection, day_id)
        return ItineraryMutationResult(
            item=None,
            itinerary=_load_day_itinerary(connection, day_id),
        )

    return _write(database_path, busy_timeout_ms, operation)
