from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier
from uuid import UUID

from app.db.connection import existing_database_connection
from app.db.itinerary import create_itinerary_item
from app.models.itinerary import ItineraryItemCreate

TRIP_ID = "10000000-0000-4000-8000-000000000001"
DAY_ID = "20000000-0000-4000-8000-000000000001"
FIRST_ITEM_ID = "40000000-0000-4000-8000-000000000001"
SECOND_ITEM_ID = "40000000-0000-4000-8000-000000000002"
THIRD_ITEM_ID = "40000000-0000-4000-8000-000000000003"
FOURTH_ITEM_ID = "40000000-0000-4000-8000-000000000004"


def _seed_day(database_path: Path, positions: tuple[int, ...] = ()) -> None:
    with existing_database_connection(database_path) as connection:
        connection.execute(
            """
            INSERT INTO trips (
                id, name, start_date, end_date, timezone
            )
            VALUES (
                ?, 'Mutation fixture', '2026-08-01', '2026-08-01',
                'Asia/Shanghai'
            )
            """,
            (TRIP_ID,),
        )
        connection.execute(
            """
            INSERT INTO days (
                id, trip_id, date, title, position, order_version
            )
            VALUES (?, ?, '2026-08-01', 'Fixture day', 0, 0)
            """,
            (DAY_ID, TRIP_ID),
        )
        for index, position in enumerate(positions, start=1):
            connection.execute(
                """
                INSERT INTO itinerary_items (
                    id, day_id, title, item_type, position
                )
                VALUES (?, ?, ?, 'task', ?)
                """,
                (
                    f"40000000-0000-4000-8000-{index:012d}",
                    DAY_ID,
                    f"Existing item {index}",
                    position,
                ),
            )


def _create(item_id: str, title: str) -> ItineraryItemCreate:
    return ItineraryItemCreate(
        id=item_id,
        title=title,
        item_type="task",
    )


def test_tail_create_normalizes_preexisting_position_gaps(
    migrated_database: Path,
) -> None:
    _seed_day(migrated_database, positions=(4, 9))

    result = create_itinerary_item(
        migrated_database,
        UUID(DAY_ID),
        _create(THIRD_ITEM_ID, "New tail item"),
    )

    assert result.itinerary.order_version == 1
    assert [item.position for item in result.itinerary.items] == [0, 1, 2]
    assert [str(item.id) for item in result.itinerary.items] == [
        FIRST_ITEM_ID,
        SECOND_ITEM_ID,
        THIRD_ITEM_ID,
    ]


def test_different_concurrent_tail_creates_are_serialized(
    migrated_database: Path,
) -> None:
    _seed_day(migrated_database)
    start = Barrier(2)

    def create_after_barrier(item_id: str, title: str) -> None:
        start.wait()
        create_itinerary_item(
            migrated_database,
            UUID(DAY_ID),
            _create(item_id, title),
        )

    with ThreadPoolExecutor(max_workers=2) as executor:
        futures = [
            executor.submit(
                create_after_barrier,
                THIRD_ITEM_ID,
                "Concurrent item three",
            ),
            executor.submit(
                create_after_barrier,
                FOURTH_ITEM_ID,
                "Concurrent item four",
            ),
        ]
        for future in futures:
            future.result()

    with existing_database_connection(migrated_database) as connection:
        day_version = connection.execute(
            "SELECT order_version FROM days WHERE id = ?",
            (DAY_ID,),
        ).fetchone()[0]
        rows = connection.execute(
            """
            SELECT id, position
            FROM itinerary_items
            WHERE day_id = ?
            ORDER BY position, id
            """,
            (DAY_ID,),
        ).fetchall()

    assert day_version == 2
    assert [int(row["position"]) for row in rows] == [0, 1]
    assert {str(row["id"]) for row in rows} == {
        THIRD_ITEM_ID,
        FOURTH_ITEM_ID,
    }


def test_concurrent_identical_create_is_stored_once(
    migrated_database: Path,
) -> None:
    _seed_day(migrated_database)
    start = Barrier(2)

    def create_after_barrier() -> bool:
        start.wait()
        result = create_itinerary_item(
            migrated_database,
            UUID(DAY_ID),
            _create(THIRD_ITEM_ID, "One idempotent item"),
        )
        return result.replayed

    with ThreadPoolExecutor(max_workers=2) as executor:
        replayed_values = [
            future.result()
            for future in (
                executor.submit(create_after_barrier),
                executor.submit(create_after_barrier),
            )
        ]

    with existing_database_connection(migrated_database) as connection:
        day_version = connection.execute(
            "SELECT order_version FROM days WHERE id = ?",
            (DAY_ID,),
        ).fetchone()[0]
        item_count = connection.execute(
            "SELECT count(*) FROM itinerary_items WHERE id = ?",
            (THIRD_ITEM_ID,),
        ).fetchone()[0]

    assert sorted(replayed_values) == [False, True]
    assert day_version == 1
    assert item_count == 1
