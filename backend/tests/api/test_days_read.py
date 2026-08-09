from __future__ import annotations

import sqlite3
from collections.abc import Callable, Iterator, Sequence
from contextlib import contextmanager
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.db import queries
from app.db.connection import existing_database_connection
from app.main import create_app

TRIP_ID = "10000000-0000-4000-8000-000000000001"
SECOND_TRIP_ID = "10000000-0000-4000-8000-000000000002"
DAY_ONE_ID = "20000000-0000-4000-8000-000000000001"
DAY_TWO_ID = "20000000-0000-4000-8000-000000000002"
PLACE_ALPHA_ID = "30000000-0000-4000-8000-000000000001"
PLACE_BETA_ID = "30000000-0000-4000-8000-000000000002"
PLACE_GAMMA_ID = "30000000-0000-4000-8000-000000000003"
ITEM_FIRST_ID = "40000000-0000-4000-8000-000000000001"
ITEM_SECOND_ID = "40000000-0000-4000-8000-000000000002"
ITEM_TASK_ID = "40000000-0000-4000-8000-000000000003"
ITEM_DAY_TWO_ID = "40000000-0000-4000-8000-000000000004"
MISSING_ID = "90000000-0000-4000-8000-000000000001"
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


class _ExecuteHookConnection:
    def __init__(
        self,
        connection: sqlite3.Connection,
        before_item_list: Callable[[], None],
    ) -> None:
        self._connection = connection
        self._before_item_list = before_item_list
        self._hook_fired = False

    def execute(
        self,
        sql: str,
        parameters: Sequence[object] = (),
    ) -> sqlite3.Cursor:
        if (
            not self._hook_fired
            and "FROM itinerary_items" in sql
            and "WHERE day_id = ?" in sql
        ):
            self._hook_fired = True
            self._before_item_list()
        return self._connection.execute(sql, parameters)

    def __getattr__(self, name: str) -> Any:
        return getattr(self._connection, name)


def _seed_sample_data(database_path: Path) -> None:
    with existing_database_connection(database_path) as connection:
        connection.execute(
            """
            INSERT INTO trips (
                id,
                name,
                summary,
                start_date,
                end_date,
                timezone
            )
            VALUES (
                ?, 'Fixture trip', 'API read fixture',
                '2026-08-01', '2026-08-02', 'Asia/Shanghai'
            )
            """,
            (TRIP_ID,),
        )
        connection.executemany(
            """
            INSERT INTO days (
                id,
                trip_id,
                date,
                title,
                summary,
                position,
                order_version
            )
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            [
                (
                    DAY_TWO_ID,
                    TRIP_ID,
                    "2026-08-02",
                    "Second day",
                    None,
                    1,
                    2,
                ),
                (
                    DAY_ONE_ID,
                    TRIP_ID,
                    "2026-08-01",
                    "First day",
                    "Arrival",
                    0,
                    7,
                ),
            ],
        )
        connection.executemany(
            """
            INSERT INTO places (
                id,
                name,
                type,
                address,
                amap_poi_id,
                needs_location_review
            )
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            [
                (
                    PLACE_GAMMA_ID,
                    "Gamma fixture",
                    "place",
                    None,
                    None,
                    1,
                ),
                (
                    PLACE_ALPHA_ID,
                    "Alpha fixture",
                    "station",
                    "Fixture address A",
                    "fixture-poi-a",
                    0,
                ),
                (
                    PLACE_BETA_ID,
                    "Beta fixture",
                    "place",
                    "Fixture address B",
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
                user_note,
                rating,
                skip_reason,
                actual_duration_minutes
            )
            VALUES (
                ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
            )
            """,
            [
                (
                    ITEM_SECOND_ID,
                    DAY_ONE_ID,
                    PLACE_BETA_ID,
                    "Second item",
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
                    None,
                    None,
                    None,
                ),
                (
                    ITEM_TASK_ID,
                    DAY_ONE_ID,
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
                    "No place task",
                    "Keep receipt",
                    None,
                    None,
                    None,
                ),
                (
                    ITEM_FIRST_ID,
                    DAY_ONE_ID,
                    PLACE_ALPHA_ID,
                    "First item",
                    "transport",
                    0,
                    "08:00:00",
                    "09:00:00",
                    60,
                    "fixed",
                    "core",
                    "completed",
                    "Fixed transport",
                    None,
                    5,
                    None,
                    55,
                ),
                (
                    ITEM_DAY_TWO_ID,
                    DAY_TWO_ID,
                    PLACE_GAMMA_ID,
                    "Day two item",
                    "place",
                    0,
                    None,
                    None,
                    None,
                    "flexible",
                    "optional",
                    "skipped",
                    None,
                    None,
                    None,
                    "time",
                    None,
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


def test_trips_list_current_and_detail_are_stable(
    api_client: TestClient,
) -> None:
    trips = api_client.get("/api/trips")
    current = api_client.get("/api/trips/current")
    detail = api_client.get(f"/api/trips/{TRIP_ID}")

    assert trips.status_code == current.status_code == detail.status_code == 200
    assert [trip["id"] for trip in trips.json()] == [TRIP_ID]
    assert current.json() == detail.json() == trips.json()[0]
    assert detail.json()["timezone"] == "Asia/Shanghai"
    assert detail.json()["start_date"] == "2026-08-01"
    assert detail.json()["created_at"].endswith(("Z", "+00:00"))


def test_trip_days_are_sorted_by_position_date_and_id(
    api_client: TestClient,
) -> None:
    response = api_client.get(f"/api/trips/{TRIP_ID}/days")

    assert response.status_code == 200
    assert [day["id"] for day in response.json()] == [
        DAY_ONE_ID,
        DAY_TWO_ID,
    ]
    assert [day["position"] for day in response.json()] == [0, 1]
    assert [day["order_version"] for day in response.json()] == [7, 2]


def test_day_detail_has_only_the_day_schema(
    api_client: TestClient,
) -> None:
    response = api_client.get(f"/api/days/{DAY_ONE_ID}")

    assert response.status_code == 200
    assert set(response.json()) == {
        "id",
        "trip_id",
        "date",
        "title",
        "summary",
        "position",
        "order_version",
        "created_at",
        "updated_at",
    }
    assert response.json()["order_version"] == 7
    assert "items" not in response.json()


def test_day_itinerary_is_sorted_and_includes_optional_places(
    api_client: TestClient,
) -> None:
    response = api_client.get(f"/api/days/{DAY_ONE_ID}/itinerary")

    assert response.status_code == 200
    payload = response.json()
    assert set(payload) == {"day", "order_version", "items"}
    assert payload["order_version"] == 7
    assert payload["day"]["id"] == DAY_ONE_ID
    assert [item["id"] for item in payload["items"]] == [
        ITEM_FIRST_ID,
        ITEM_SECOND_ID,
        ITEM_TASK_ID,
    ]
    assert [item["position"] for item in payload["items"]] == [0, 1, 2]
    assert all(
        set(item) == ITINERARY_ITEM_RESPONSE_FIELDS
        for item in payload["items"]
    )
    assert payload["items"][0]["place"]["id"] == PLACE_ALPHA_ID
    assert payload["items"][2]["place_id"] is None
    assert payload["items"][2]["place"] is None
    assert payload["items"][0]["planned_start"] == "08:00:00"


def test_day_itinerary_uses_one_snapshot_during_a_concurrent_reorder(
    api_client: TestClient,
    sample_database: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    writer_committed = False

    def commit_reorder() -> None:
        nonlocal writer_committed
        if writer_committed:
            return
        with existing_database_connection(sample_database) as writer:
            writer.execute("BEGIN IMMEDIATE")
            writer.execute(
                """
                UPDATE itinerary_items
                SET position = position + 100
                WHERE day_id = ?
                """,
                (DAY_ONE_ID,),
            )
            writer.executemany(
                """
                UPDATE itinerary_items
                SET position = ?
                WHERE id = ?
                """,
                [
                    (0, ITEM_SECOND_ID),
                    (1, ITEM_FIRST_ID),
                    (2, ITEM_TASK_ID),
                ],
            )
            writer.execute(
                """
                UPDATE days
                SET order_version = 8
                WHERE id = ?
                """,
                (DAY_ONE_ID,),
            )
            writer.execute(
                """
                UPDATE places
                SET name = 'Alpha committed'
                WHERE id = ?
                """,
                (PLACE_ALPHA_ID,),
            )
            writer.commit()
        writer_committed = True

    real_connection_factory = existing_database_connection

    @contextmanager
    def hooked_connection(
        database_path: str | Path,
        *,
        busy_timeout_ms: int,
    ) -> Iterator[_ExecuteHookConnection]:
        with real_connection_factory(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
        ) as connection:
            yield _ExecuteHookConnection(connection, commit_reorder)

    monkeypatch.setattr(
        queries,
        "existing_database_connection",
        hooked_connection,
    )

    original_snapshot = api_client.get(
        f"/api/days/{DAY_ONE_ID}/itinerary"
    )
    next_snapshot = api_client.get(
        f"/api/days/{DAY_ONE_ID}/itinerary"
    )

    assert writer_committed is True
    assert original_snapshot.status_code == next_snapshot.status_code == 200
    assert original_snapshot.json()["order_version"] == 7
    assert [item["id"] for item in original_snapshot.json()["items"]] == [
        ITEM_FIRST_ID,
        ITEM_SECOND_ID,
        ITEM_TASK_ID,
    ]
    assert (
        original_snapshot.json()["items"][0]["place"]["name"]
        == "Alpha fixture"
    )
    assert next_snapshot.json()["order_version"] == 8
    assert [item["id"] for item in next_snapshot.json()["items"]] == [
        ITEM_SECOND_ID,
        ITEM_FIRST_ID,
        ITEM_TASK_ID,
    ]
    next_items = {
        item["id"]: item
        for item in next_snapshot.json()["items"]
    }
    assert next_items[ITEM_FIRST_ID]["place"]["name"] == "Alpha committed"


def test_places_list_and_detail_use_stable_public_fields(
    api_client: TestClient,
) -> None:
    places = api_client.get("/api/places")
    detail = api_client.get(f"/api/places/{PLACE_ALPHA_ID}")

    assert places.status_code == detail.status_code == 200
    assert [place["name"] for place in places.json()] == [
        "Alpha fixture",
        "Beta fixture",
        "Gamma fixture",
    ]
    assert detail.json()["id"] == PLACE_ALPHA_ID
    assert detail.json()["needs_location_review"] is False
    assert set(detail.json()) == PLACE_RESPONSE_FIELDS
    assert "_sa_instance_state" not in detail.text
    assert "rowid" not in detail.text


def test_itinerary_item_detail_includes_its_place(
    api_client: TestClient,
) -> None:
    response = api_client.get(
        f"/api/itinerary-items/{ITEM_FIRST_ID}"
    )

    assert response.status_code == 200
    assert response.json()["id"] == ITEM_FIRST_ID
    assert response.json()["status"] == "completed"
    assert response.json()["rating"] == 5
    assert response.json()["place"]["id"] == PLACE_ALPHA_ID
    assert set(response.json()) == ITINERARY_ITEM_RESPONSE_FIELDS
    assert set(response.json()["place"]) == PLACE_RESPONSE_FIELDS


def test_future_place_and_item_columns_do_not_change_legacy_read_shapes(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    places_path = "/api/places"
    place_path = f"/api/places/{PLACE_ALPHA_ID}"
    itinerary_path = f"/api/days/{DAY_ONE_ID}/itinerary"
    item_path = f"/api/itinerary-items/{ITEM_FIRST_ID}"

    before_places = api_client.get(places_path)
    before_place = api_client.get(place_path)
    before_itinerary = api_client.get(itinerary_path)
    before_item = api_client.get(item_path)
    assert {
        before_places.status_code,
        before_place.status_code,
        before_itinerary.status_code,
        before_item.status_code,
    } == {200}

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

    after_places = api_client.get(places_path)
    after_place = api_client.get(place_path)
    after_itinerary = api_client.get(itinerary_path)
    after_item = api_client.get(item_path)
    assert {
        after_places.status_code,
        after_place.status_code,
        after_itinerary.status_code,
        after_item.status_code,
    } == {200}

    assert after_places.json() == before_places.json()
    assert after_place.json() == before_place.json()
    assert after_itinerary.json() == before_itinerary.json()
    assert after_item.json() == before_item.json()

    assert all(
        set(place) == PLACE_RESPONSE_FIELDS
        for place in after_places.json()
    )
    assert set(after_place.json()) == PLACE_RESPONSE_FIELDS
    itinerary = after_itinerary.json()
    assert [item["position"] for item in itinerary["items"]] == [0, 1, 2]
    assert all(
        set(item) == ITINERARY_ITEM_RESPONSE_FIELDS
        for item in itinerary["items"]
    )
    assert set(after_item.json()) == ITINERARY_ITEM_RESPONSE_FIELDS
    assert set(after_item.json()["place"]) == PLACE_RESPONSE_FIELDS


@pytest.mark.parametrize(
    "path",
    [
        f"/api/trips/{MISSING_ID}",
        f"/api/trips/{MISSING_ID}/days",
        f"/api/days/{MISSING_ID}",
        f"/api/days/{MISSING_ID}/itinerary",
        f"/api/places/{MISSING_ID}",
        f"/api/itinerary-items/{MISSING_ID}",
    ],
)
def test_missing_resources_return_the_structured_error(
    api_client: TestClient,
    path: str,
) -> None:
    response = api_client.get(path)

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "not_found"
    assert response.json()["error"]["message"].endswith("not found")
    assert response.json()["error"]["retryable"] is False


@pytest.mark.parametrize(
    ("path", "field"),
    [
        ("/api/trips/not-a-uuid", "path.trip_id"),
        ("/api/days/not-a-uuid", "path.day_id"),
        ("/api/places/not-a-uuid", "path.place_id"),
        (
            "/api/itinerary-items/not-a-uuid",
            "path.item_id",
        ),
    ],
)
def test_invalid_ids_return_structured_validation_details(
    api_client: TestClient,
    path: str,
    field: str,
) -> None:
    response = api_client.get(path)

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert response.json()["error"]["retryable"] is False
    assert response.json()["error"]["details"][0]["field"] == field


def test_empty_database_lists_are_empty(
    test_settings: Settings,
) -> None:
    with TestClient(create_app(test_settings)) as client:
        trips = client.get("/api/trips")
        places = client.get("/api/places")
        current = client.get("/api/trips/current")

    assert trips.status_code == places.status_code == 200
    assert trips.json() == []
    assert places.json() == []
    assert current.status_code == 404
    assert current.json()["error"]["code"] == "not_found"


def test_trip_without_days_returns_an_empty_list(
    test_settings: Settings,
) -> None:
    with TestClient(create_app(test_settings)):
        pass
    with existing_database_connection(
        test_settings.database_path
    ) as connection:
        connection.execute(
            """
            INSERT INTO trips (
                id, name, start_date, end_date, timezone
            )
            VALUES (
                ?, 'Empty trip', '2026-08-01', '2026-08-01',
                'Asia/Shanghai'
            )
            """,
            (TRIP_ID,),
        )

    with TestClient(create_app(test_settings)) as client:
        response = client.get(f"/api/trips/{TRIP_ID}/days")

    assert response.status_code == 200
    assert response.json() == []


def test_multiple_trips_make_current_selection_an_explicit_conflict(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    with existing_database_connection(sample_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (
                id, name, start_date, end_date, timezone
            )
            VALUES (
                ?, 'Second trip', '2026-09-01', '2026-09-02',
                'Asia/Shanghai'
            )
            """,
            (SECOND_TRIP_ID,),
        )

    response = api_client.get("/api/trips/current")

    assert response.status_code == 409
    assert response.json() == {
        "error": {
            "code": "conflict",
            "message": (
                "A current trip cannot be selected while multiple trips exist."
            ),
            "retryable": False,
        }
    }


def test_database_failure_is_structured_and_hides_the_path(
    test_settings: Settings,
) -> None:
    with TestClient(create_app(test_settings)) as client:
        for suffix in ("", "-wal", "-shm"):
            Path(f"{test_settings.database_path}{suffix}").unlink(
                missing_ok=True
            )
        test_settings.database_path.mkdir()

        response = client.get("/api/trips")

    assert response.status_code == 500
    assert response.json() == {
        "error": {
            "code": "database_unavailable",
            "message": "The itinerary database is currently unavailable.",
            "retryable": True,
        }
    }
    assert str(test_settings.database_path) not in response.text
    assert "SELECT" not in response.text


def test_read_after_database_deletion_does_not_create_a_replacement(
    test_settings: Settings,
) -> None:
    with TestClient(create_app(test_settings)) as client:
        assert test_settings.database_path.is_file()
        test_settings.database_path.unlink()

        response = client.get("/api/trips")

        assert response.status_code == 500
        assert response.json()["error"]["code"] == "database_unavailable"
        assert response.json()["error"]["retryable"] is True
        assert str(test_settings.database_path) not in response.text
        assert not test_settings.database_path.exists()

    assert not test_settings.database_path.exists()


def test_malformed_persisted_uuid_returns_sanitized_data_integrity_error(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    malformed_uuid = "private-malformed-uuid-value"
    with existing_database_connection(sample_database) as connection:
        connection.execute(
            """
            INSERT INTO trips (
                id, name, start_date, end_date, timezone
            )
            VALUES (
                ?, 'Corrupted trip', '2026-09-01', '2026-09-02',
                'Asia/Shanghai'
            )
            """,
            (malformed_uuid,),
        )

    response = api_client.get("/api/trips")

    assert response.status_code == 500
    assert response.headers["content-type"].startswith("application/json")
    assert response.json() == {
        "error": {
            "code": "data_integrity",
            "message": "Stored itinerary data could not be read safely.",
            "retryable": False,
        }
    }
    for forbidden in (
        malformed_uuid,
        "ValidationError",
        str(sample_database),
        Path.home().name,
        "SELECT",
        "Traceback",
        "<html",
    ):
        assert forbidden not in response.text


def test_malformed_persisted_timestamp_returns_sanitized_data_integrity_error(
    api_client: TestClient,
    sample_database: Path,
) -> None:
    malformed_timestamp = "private-malformed-timestamp-value"
    with existing_database_connection(sample_database) as connection:
        connection.execute("PRAGMA ignore_check_constraints = ON")
        connection.execute(
            """
            UPDATE trips
            SET created_at = ?, updated_at = ?
            WHERE id = ?
            """,
            (malformed_timestamp, malformed_timestamp, TRIP_ID),
        )

    response = api_client.get(f"/api/trips/{TRIP_ID}")

    assert response.status_code == 500
    assert response.headers["content-type"].startswith("application/json")
    assert response.json()["error"] == {
        "code": "data_integrity",
        "message": "Stored itinerary data could not be read safely.",
        "retryable": False,
    }
    for forbidden in (
        malformed_timestamp,
        "ValidationError",
        str(sample_database),
        Path.home().name,
        "SELECT",
        "Traceback",
        "<html",
    ):
        assert forbidden not in response.text


def test_read_json_is_identical_after_application_restart(
    test_settings: Settings,
    sample_database: Path,
) -> None:
    assert test_settings.database_path == sample_database
    with TestClient(create_app(test_settings)) as first_client:
        before_restart = first_client.get(
            f"/api/days/{DAY_ONE_ID}/itinerary"
        )

    with TestClient(create_app(test_settings)) as second_client:
        after_restart = second_client.get(
            f"/api/days/{DAY_ONE_ID}/itinerary"
        )

    assert before_restart.status_code == after_restart.status_code == 200
    assert after_restart.json() == before_restart.json()


def test_openapi_lists_only_read_business_routes(
    api_client: TestClient,
) -> None:
    response = api_client.get("/api/openapi.json")

    assert response.status_code == 200
    document = response.json()
    expected_paths = {
        "/api/trips",
        "/api/trips/current",
        "/api/trips/{trip_id}",
        "/api/trips/{trip_id}/days",
        "/api/days/{day_id}",
        "/api/days/{day_id}/itinerary",
        "/api/places",
        "/api/places/{place_id}",
        "/api/itinerary-items/{item_id}",
    }
    assert expected_paths.issubset(document["paths"])
    for path in expected_paths:
        assert set(document["paths"][path]) == {"get"}
