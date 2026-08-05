from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.db.connection import existing_database_connection
from app.db.migrations import migrate_database
from app.main import create_app

TRIP_ID = "10000000-0000-4000-8000-000000000001"
DAY_ID = "20000000-0000-4000-8000-000000000001"
PLACE_ID = "30000000-0000-4000-8000-000000000001"
ITEM_ID = "40000000-0000-4000-8000-000000000001"


def _seed_trip_day_and_place(database_path: Path) -> None:
    with existing_database_connection(database_path) as connection:
        connection.execute(
            """
            INSERT INTO trips (
                id, name, start_date, end_date, timezone
            )
            VALUES (
                ?, 'Restart fixture', '2026-08-01', '2026-08-01',
                'Asia/Shanghai'
            )
            """,
            (TRIP_ID,),
        )
        connection.execute(
            """
            INSERT INTO days (
                id, trip_id, date, title, position
            )
            VALUES (?, ?, '2026-08-01', 'Restart day', 0)
            """,
            (DAY_ID, TRIP_ID),
        )
        connection.execute(
            """
            INSERT INTO places (
                id,
                name,
                type,
                longitude,
                latitude,
                needs_location_review
            )
            VALUES (?, 'Restart place', 'place', 102.7, 25.04, 0)
            """,
            (PLACE_ID,),
        )


def test_crud_persists_across_application_lifecycles(
    test_settings: Settings,
) -> None:
    migrate_database(
        test_settings.database_path,
        require_temporary=True,
    )
    _seed_trip_day_and_place(test_settings.database_path)

    with TestClient(create_app(test_settings)) as first_client:
        created = first_client.post(
            f"/api/days/{DAY_ID}/itinerary-items",
            json={
                "id": ITEM_ID,
                "place_id": PLACE_ID,
                "title": "Created before restart",
                "item_type": "place",
                "planned_start": "09:00:00",
                "planned_end": "10:00:00",
                "duration_minutes": 60,
                "time_mode": "fixed",
                "priority": "core",
                "description": "Persist this description",
                "user_note": "Persist this note",
            },
        )
        edited = first_client.patch(
            f"/api/days/{DAY_ID}/itinerary-items/{ITEM_ID}",
            json={
                "title": "Edited before restart",
                "planned_start": "09:30:00",
                "planned_end": "10:30:00",
            },
        )

    assert created.status_code == 201
    assert edited.status_code == 200
    expected_item = edited.json()["item"]
    expected_itinerary = edited.json()["itinerary"]

    with TestClient(create_app(test_settings)) as second_client:
        item_after_restart = second_client.get(
            f"/api/itinerary-items/{ITEM_ID}"
        )
        itinerary_after_restart = second_client.get(
            f"/api/days/{DAY_ID}/itinerary"
        )
        deleted = second_client.delete(
            f"/api/days/{DAY_ID}/itinerary-items/{ITEM_ID}"
        )

    assert item_after_restart.status_code == 200
    assert item_after_restart.json() == expected_item
    assert itinerary_after_restart.status_code == 200
    assert itinerary_after_restart.json() == expected_itinerary
    assert deleted.status_code == 200
    assert deleted.json()["itinerary"]["order_version"] == 2
    assert deleted.json()["itinerary"]["items"] == []

    with TestClient(create_app(test_settings)) as third_client:
        missing_item = third_client.get(
            f"/api/itinerary-items/{ITEM_ID}"
        )
        place_after_delete = third_client.get(f"/api/places/{PLACE_ID}")
        itinerary_after_delete = third_client.get(
            f"/api/days/{DAY_ID}/itinerary"
        )

    assert missing_item.status_code == 404
    assert place_after_delete.status_code == 200
    assert place_after_delete.json()["id"] == PLACE_ID
    assert itinerary_after_delete.status_code == 200
    assert itinerary_after_delete.json() == deleted.json()["itinerary"]
