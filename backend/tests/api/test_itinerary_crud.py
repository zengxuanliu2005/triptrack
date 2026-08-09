from __future__ import annotations

import sqlite3
from collections.abc import Iterator
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.db import itinerary as itinerary_mutations
from app.db.connection import existing_database_connection
from app.main import create_app

TRIP_ID = "10000000-0000-4000-8000-000000000001"
DAY_ID = "20000000-0000-4000-8000-000000000001"
OTHER_DAY_ID = "20000000-0000-4000-8000-000000000002"
PLACE_ID = "30000000-0000-4000-8000-000000000001"
OTHER_PLACE_ID = "30000000-0000-4000-8000-000000000002"
FIRST_ITEM_ID = "40000000-0000-4000-8000-000000000001"
MIDDLE_ITEM_ID = "40000000-0000-4000-8000-000000000002"
LAST_ITEM_ID = "40000000-0000-4000-8000-000000000003"
NEW_ITEM_ID = "40000000-0000-4000-8000-000000000004"
MISSING_ID = "90000000-0000-4000-8000-000000000001"


def _seed_sample_data(database_path: Path) -> None:
    with existing_database_connection(database_path) as connection:
        connection.execute(
            """
            INSERT INTO trips (
                id, name, start_date, end_date, timezone
            )
            VALUES (
                ?, 'M2 fixture trip', '2026-08-01', '2026-08-02',
                'Asia/Shanghai'
            )
            """,
            (TRIP_ID,),
        )
        connection.executemany(
            """
            INSERT INTO days (
                id, trip_id, date, title, position, order_version
            )
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            [
                (DAY_ID, TRIP_ID, "2026-08-01", "First day", 0, 4),
                (OTHER_DAY_ID, TRIP_ID, "2026-08-02", "Other day", 1, 1),
            ],
        )
        connection.executemany(
            """
            INSERT INTO places (
                id,
                name,
                type,
                address,
                longitude,
                latitude,
                needs_location_review
            )
            VALUES (?, ?, 'place', ?, ?, ?, ?)
            """,
            [
                (
                    PLACE_ID,
                    "Verified fixture place",
                    "Fixture address",
                    102.7001,
                    25.0401,
                    0,
                ),
                (
                    OTHER_PLACE_ID,
                    "Review fixture place",
                    None,
                    None,
                    None,
                    1,
                ),
            ],
        )
        connection.executemany(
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
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                (
                    FIRST_ITEM_ID,
                    DAY_ID,
                    PLACE_ID,
                    "Fixed train",
                    "transport",
                    0,
                    "08:00:00",
                    "09:00:00",
                    60,
                    "fixed",
                    "core",
                    "completed",
                    "Keep the fixed time visible",
                    None,
                ),
                (
                    MIDDLE_ITEM_ID,
                    DAY_ID,
                    OTHER_PLACE_ID,
                    "Middle place",
                    "place",
                    1,
                    "10:00:00",
                    "11:00:00",
                    60,
                    "suggested",
                    "optional",
                    "planned",
                    None,
                    None,
                ),
                (
                    LAST_ITEM_ID,
                    DAY_ID,
                    None,
                    "Store luggage",
                    "task",
                    2,
                    None,
                    None,
                    20,
                    "flexible",
                    "core",
                    "planned",
                    "No-place task",
                    "Keep receipt",
                ),
            ],
        )


@pytest.fixture
def sample_database(migrated_database: Path) -> Path:
    _seed_sample_data(migrated_database)
    return migrated_database


@pytest.fixture
def api_client(
    test_settings: Settings,
    sample_database: Path,
) -> Iterator[TestClient]:
    assert test_settings.database_path == sample_database
    with TestClient(create_app(test_settings)) as client:
        yield client


def _create_payload(
    *,
    item_id: str = NEW_ITEM_ID,
    place_id: str | None = PLACE_ID,
) -> dict[str, object]:
    return {
        "id": item_id,
        "place_id": place_id,
        "title": "Afternoon stop",
        "item_type": "place" if place_id is not None else "task",
        "planned_start": "14:00:00",
        "planned_end": "15:30:00",
        "duration_minutes": 90,
        "time_mode": "suggested",
        "priority": "core",
        "description": "Created through the M2 API",
        "user_note": "Keep this input on failure",
    }


def _day_state(
    database_path: Path,
) -> tuple[int, list[tuple[str, int]]]:
    with existing_database_connection(database_path) as connection:
        version = int(
            connection.execute(
                "SELECT order_version FROM days WHERE id = ?",
                (DAY_ID,),
            ).fetchone()[0]
        )
        rows = connection.execute(
            """
            SELECT id, position
            FROM itinerary_items
            WHERE day_id = ?
            ORDER BY position, id
            """,
            (DAY_ID,),
        ).fetchall()
    return version, [(str(row["id"]), int(row["position"])) for row in rows]


def test_create_appends_and_returns_the_authoritative_day(
    api_client: TestClient,
) -> None:
    response = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=_create_payload(),
    )

    assert response.status_code == 201
    payload = response.json()
    assert payload["item"]["id"] == NEW_ITEM_ID
    assert payload["item"]["position"] == 3
    assert payload["item"]["status"] == "planned"
    assert payload["item"]["planned_start"] == "14:00:00"
    assert payload["item"]["place"]["id"] == PLACE_ID
    assert payload["itinerary"]["order_version"] == 5
    assert [item["position"] for item in payload["itinerary"]["items"]] == [
        0,
        1,
        2,
        3,
    ]

    persisted = api_client.get(f"/api/days/{DAY_ID}/itinerary")
    assert persisted.status_code == 200
    assert persisted.json() == payload["itinerary"]


def test_create_allows_a_task_without_a_place(
    api_client: TestClient,
) -> None:
    response = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=_create_payload(place_id=None),
    )

    assert response.status_code == 201
    assert response.json()["item"]["place_id"] is None
    assert response.json()["item"]["place"] is None
    assert response.json()["item"]["item_type"] == "task"


def test_mutation_snapshots_ignore_future_place_and_item_columns(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    legacy_itinerary = api_client.get(f"/api/days/{DAY_ID}/itinerary")
    assert legacy_itinerary.status_code == 200
    legacy_item_fields = set(legacy_itinerary.json()["items"][0])
    legacy_place_fields = set(legacy_itinerary.json()["items"][0]["place"])

    with existing_database_connection(sample_database) as connection:
        connection.execute(
            """
            ALTER TABLE places
            ADD COLUMN future_provider_test_column TEXT
            """
        )
        connection.execute(
            """
            ALTER TABLE itinerary_items
            ADD COLUMN future_event_test_column TEXT
            """
        )
        connection.execute(
            """
            UPDATE places
            SET future_provider_test_column = 'future-provider-value'
            """
        )
        connection.execute(
            """
            UPDATE itinerary_items
            SET future_event_test_column = 'future-event-value'
            """
        )

    created = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=_create_payload(),
    )
    updated = api_client.patch(
        f"/api/days/{DAY_ID}/itinerary-items/{NEW_ITEM_ID}",
        json={"title": "Updated future-compatible item"},
    )
    deleted = api_client.delete(
        f"/api/days/{DAY_ID}/itinerary-items/{NEW_ITEM_ID}"
    )

    assert created.status_code == 201
    assert updated.status_code == deleted.status_code == 200
    assert created.json()["itinerary"]["order_version"] == 5
    assert updated.json()["itinerary"]["order_version"] == 5
    assert deleted.json()["itinerary"]["order_version"] == 6

    for response in (created, updated, deleted):
        payload = response.json()
        assert set(payload) == {"item", "itinerary"}
        assert set(payload["itinerary"]) == {"day", "order_version", "items"}
        assert all(
            set(item) == legacy_item_fields
            for item in payload["itinerary"]["items"]
        )
        assert all(
            item["place"] is None
            or set(item["place"]) == legacy_place_fields
            for item in payload["itinerary"]["items"]
        )

    assert set(created.json()["item"]) == legacy_item_fields
    assert set(updated.json()["item"]) == legacy_item_fields
    assert deleted.json()["item"] is None
    assert [
        (item["id"], item["position"])
        for item in deleted.json()["itinerary"]["items"]
    ] == [
        (FIRST_ITEM_ID, 0),
        (MIDDLE_ITEM_ID, 1),
        (LAST_ITEM_ID, 2),
    ]


def test_identical_create_replay_is_idempotent(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    first = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=_create_payload(),
    )
    replay = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=_create_payload(),
    )

    assert first.status_code == 201
    assert replay.status_code == 200
    assert replay.json() == first.json()
    version, rows = _day_state(sample_database)
    assert version == 5
    assert [item_id for item_id, _ in rows].count(NEW_ITEM_ID) == 1


def test_reused_create_id_with_different_content_conflicts_without_writing(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    first = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=_create_payload(),
    )
    changed_payload = _create_payload()
    changed_payload["title"] = "Different retry content"

    conflict = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=changed_payload,
    )

    assert first.status_code == 201
    assert conflict.status_code == 409
    assert conflict.json()["error"] == {
        "code": "conflict",
        "message": (
            "An itinerary item with this id already exists with different "
            "content."
        ),
        "retryable": False,
    }
    version, rows = _day_state(sample_database)
    assert version == 5
    assert len(rows) == 4


def test_create_collision_with_invalid_persisted_day_uuid_is_data_integrity(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    invalid_day_id = "persisted-invalid-day-id"
    with existing_database_connection(sample_database) as connection:
        connection.execute(
            """
            INSERT INTO days (
                id, trip_id, date, title, position, order_version
            )
            VALUES (?, ?, '2026-08-03', 'Invalid id day', 2, 9)
            """,
            (invalid_day_id, TRIP_ID),
        )
        connection.execute(
            """
            INSERT INTO itinerary_items (
                id, day_id, title, item_type, position
            )
            VALUES (?, ?, 'Existing collision', 'task', 0)
            """,
            (NEW_ITEM_ID, invalid_day_id),
        )

    before_day_state = _day_state(sample_database)
    with existing_database_connection(sample_database) as connection:
        before_rows = connection.execute(
            """
            SELECT id, day_id, position
            FROM itinerary_items
            ORDER BY day_id, position, id
            """
        ).fetchall()
        before_invalid_day_version = connection.execute(
            "SELECT order_version FROM days WHERE id = ?",
            (invalid_day_id,),
        ).fetchone()[0]

    response = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=_create_payload(),
    )

    assert response.status_code == 500
    assert response.headers["content-type"].startswith("application/json")
    assert response.json()["error"] == {
        "code": "data_integrity",
        "message": "Stored itinerary data could not be read safely.",
        "retryable": False,
    }
    response_text = response.text
    for private_value in (
        invalid_day_id,
        "ValueError",
        "UUID",
        "SELECT",
        "INSERT",
        str(sample_database),
        "traceback",
    ):
        assert private_value not in response_text

    assert _day_state(sample_database) == before_day_state
    with existing_database_connection(sample_database) as connection:
        after_rows = connection.execute(
            """
            SELECT id, day_id, position
            FROM itinerary_items
            ORDER BY day_id, position, id
            """
        ).fetchall()
        after_invalid_day_version = connection.execute(
            "SELECT order_version FROM days WHERE id = ?",
            (invalid_day_id,),
        ).fetchone()[0]
    assert [tuple(row) for row in after_rows] == [
        tuple(row) for row in before_rows
    ]
    assert after_invalid_day_version == before_invalid_day_version == 9


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("title", "   "),
        ("planned_start", "09:00"),
        ("planned_start", "24:00:00"),
        ("duration_minutes", -1),
        ("duration_minutes", True),
        ("time_mode", "unknown"),
        ("priority", "unknown"),
        ("status", "completed"),
        ("position", 0),
    ],
)
def test_create_rejects_invalid_or_out_of_scope_fields_without_writing(
    api_client: TestClient,
    sample_database: Path,
    field: str,
    value: object,
) -> None:
    payload = _create_payload()
    payload[field] = value

    response = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=payload,
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert response.json()["error"]["retryable"] is False
    assert _day_state(sample_database)[0] == 4
    assert len(_day_state(sample_database)[1]) == 3


def test_create_rejects_reversed_times_without_writing(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    payload = _create_payload()
    payload["planned_start"] = "16:00:00"
    payload["planned_end"] = "15:00:00"

    response = api_client.post(
        f"/api/days/{DAY_ID}/itinerary-items",
        json=payload,
    )

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert _day_state(sample_database)[0] == 4
    assert len(_day_state(sample_database)[1]) == 3


@pytest.mark.parametrize(
    ("day_id", "place_id", "message"),
    [
        (MISSING_ID, PLACE_ID, "Day not found"),
        (DAY_ID, MISSING_ID, "Place not found"),
    ],
)
def test_create_reports_missing_day_or_place(
    api_client: TestClient,
    day_id: str,
    place_id: str,
    message: str,
) -> None:
    response = api_client.post(
        f"/api/days/{day_id}/itinerary-items",
        json=_create_payload(place_id=place_id),
    )

    assert response.status_code == 404
    assert response.json()["error"]["message"] == message


def test_patch_updates_only_editable_fields_without_changing_order_version(
    api_client: TestClient,
) -> None:
    before = api_client.get(f"/api/itinerary-items/{MIDDLE_ITEM_ID}")
    response = api_client.patch(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}",
        json={
            "title": "Edited middle place",
            "planned_start": "12:00:00",
            "planned_end": "13:30:00",
            "time_mode": "fixed",
            "user_note": "Edited note",
        },
    )

    assert before.status_code == response.status_code == 200
    payload = response.json()
    assert payload["item"]["title"] == "Edited middle place"
    assert payload["item"]["planned_start"] == "12:00:00"
    assert payload["item"]["planned_end"] == "13:30:00"
    assert payload["item"]["time_mode"] == "fixed"
    assert payload["item"]["user_note"] == "Edited note"
    assert payload["item"]["position"] == 1
    assert payload["item"]["status"] == before.json()["status"]
    assert payload["itinerary"]["order_version"] == 4


def test_identical_patch_is_a_no_op(
    api_client: TestClient,
) -> None:
    first = api_client.patch(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}",
        json={"title": "Middle place"},
    )
    second = api_client.patch(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}",
        json={"title": "Middle place"},
    )

    assert first.status_code == second.status_code == 200
    assert second.json() == first.json()
    assert second.json()["itinerary"]["order_version"] == 4


def test_patch_can_clear_nullable_fields(
    api_client: TestClient,
) -> None:
    response = api_client.patch(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}",
        json={
            "place_id": None,
            "planned_start": None,
            "planned_end": None,
            "duration_minutes": None,
            "description": None,
            "user_note": None,
        },
    )

    assert response.status_code == 200
    assert response.json()["item"]["place_id"] is None
    assert response.json()["item"]["place"] is None
    assert response.json()["item"]["planned_start"] is None
    assert response.json()["item"]["duration_minutes"] is None


@pytest.mark.parametrize(
    "body",
    [
        {},
        {"title": None},
        {"planned_start": "12:00"},
        {"position": 0},
        {"day_id": OTHER_DAY_ID},
        {"status": "completed"},
    ],
)
def test_patch_rejects_empty_invalid_or_out_of_scope_changes(
    api_client: TestClient,
    body: dict[str, object | None],
) -> None:
    before = api_client.get(f"/api/itinerary-items/{MIDDLE_ITEM_ID}")
    response = api_client.patch(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}",
        json=body,
    )
    after = api_client.get(f"/api/itinerary-items/{MIDDLE_ITEM_ID}")

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert after.json() == before.json()


def test_patch_validates_times_after_merging_with_the_stored_item(
    api_client: TestClient,
) -> None:
    before = api_client.get(f"/api/itinerary-items/{MIDDLE_ITEM_ID}")
    response = api_client.patch(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}",
        json={"planned_start": "12:00:00"},
    )
    after = api_client.get(f"/api/itinerary-items/{MIDDLE_ITEM_ID}")

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert response.json()["error"]["details"][0]["field"] == "body"
    assert after.json() == before.json()


@pytest.mark.parametrize(
    ("day_id", "item_id", "message"),
    [
        (MISSING_ID, MIDDLE_ITEM_ID, "Day not found"),
        (OTHER_DAY_ID, MIDDLE_ITEM_ID, "Itinerary item not found"),
        (DAY_ID, MISSING_ID, "Itinerary item not found"),
    ],
)
def test_patch_reports_missing_or_wrong_day_items(
    api_client: TestClient,
    day_id: str,
    item_id: str,
    message: str,
) -> None:
    response = api_client.patch(
        f"/api/days/{day_id}/itinerary-items/{item_id}",
        json={"title": "Should not save"},
    )

    assert response.status_code == 404
    assert response.json()["error"]["message"] == message


def test_delete_normalizes_positions_increments_version_and_keeps_place(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    response = api_client.delete(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}"
    )

    assert response.status_code == 200
    assert response.json()["item"] is None
    assert response.json()["itinerary"]["order_version"] == 5
    assert [
        (item["id"], item["position"])
        for item in response.json()["itinerary"]["items"]
    ] == [(FIRST_ITEM_ID, 0), (LAST_ITEM_ID, 1)]
    assert api_client.get(
        f"/api/itinerary-items/{MIDDLE_ITEM_ID}"
    ).status_code == 404
    place_response = api_client.get(f"/api/places/{OTHER_PLACE_ID}")
    assert place_response.status_code == 200
    assert place_response.json()["id"] == OTHER_PLACE_ID
    assert _day_state(sample_database)[0] == 5


def test_repeated_delete_is_safe_and_does_not_increment_again(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    first = api_client.delete(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}"
    )
    repeated = api_client.delete(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}"
    )

    assert first.status_code == 200
    assert repeated.status_code == 404
    assert repeated.json()["error"]["code"] == "not_found"
    assert _day_state(sample_database)[0] == 5


def test_delete_rolls_back_when_position_normalization_fails(
    api_client: TestClient,
    sample_database: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    before = _day_state(sample_database)

    def fail_normalization(
        _connection: sqlite3.Connection,
        _day_id: object,
    ) -> None:
        raise sqlite3.OperationalError("private injected failure")

    monkeypatch.setattr(
        itinerary_mutations,
        "_normalize_positions",
        fail_normalization,
    )

    response = api_client.delete(
        f"/api/days/{DAY_ID}/itinerary-items/{MIDDLE_ITEM_ID}"
    )

    assert response.status_code == 500
    assert response.json()["error"] == {
        "code": "database_unavailable",
        "message": "The itinerary database is currently unavailable.",
        "retryable": True,
    }
    assert "private injected failure" not in response.text
    assert _day_state(sample_database) == before


def test_write_after_database_deletion_does_not_create_a_replacement(
    test_settings: Settings,
) -> None:
    with TestClient(create_app(test_settings)) as client:
        assert test_settings.database_path.is_file()
        test_settings.database_path.unlink()

        response = client.post(
            f"/api/days/{DAY_ID}/itinerary-items",
            json=_create_payload(),
        )

        assert response.status_code == 500
        assert response.json()["error"]["code"] == "database_unavailable"
        assert response.json()["error"]["retryable"] is True
        assert str(test_settings.database_path) not in response.text
        assert not test_settings.database_path.exists()


def test_openapi_adds_writes_without_changing_m1_read_methods(
    api_client: TestClient,
) -> None:
    document = api_client.get("/api/openapi.json").json()

    assert set(document["paths"]["/api/days/{day_id}/itinerary"]) == {"get"}
    assert set(document["paths"]["/api/itinerary-items/{item_id}"]) == {
        "get"
    }
    assert set(
        document["paths"]["/api/days/{day_id}/itinerary-items"]
    ) == {"post"}
    assert set(
        document["paths"][
            "/api/days/{day_id}/itinerary-items/{item_id}"
        ]
    ) == {"patch", "delete"}
