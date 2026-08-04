from __future__ import annotations

from collections.abc import Callable
from pathlib import Path
from uuid import UUID

from fastapi import FastAPI, Request

from app.api.errors import (
    ErrorResponse,
    conflict,
    data_integrity_error,
    database_unavailable,
    not_found,
)
from app.db import queries
from app.db.connection import (
    DatabaseDataIntegrityError,
    DatabaseUnavailableError,
)
from app.models.core import (
    DayItineraryRead,
    DayRead,
    ItineraryItemRead,
    PlaceRead,
    TripRead,
)

DATABASE_ERROR_RESPONSE = {
    500: {
        "model": ErrorResponse,
        "description": "The database could not fulfill the read safely.",
    }
}
CURRENT_TRIP_ERROR_RESPONSES = {
    404: {
        "model": ErrorResponse,
        "description": "No trip exists.",
    },
    409: {
        "model": ErrorResponse,
        "description": "A unique current trip cannot be selected.",
    },
    **DATABASE_ERROR_RESPONSE,
}
RESOURCE_ERROR_RESPONSES = {
    404: {
        "model": ErrorResponse,
        "description": "The requested resource does not exist.",
    },
    422: {
        "model": ErrorResponse,
        "description": "A path parameter is invalid.",
    },
    **DATABASE_ERROR_RESPONSE,
}


def _database_settings(request: Request) -> tuple[Path, int]:
    settings = request.app.state.settings
    return settings.database_path, settings.database_busy_timeout_ms


def _run_read[Result](operation: Callable[[], Result]) -> Result:
    try:
        return operation()
    except DatabaseDataIntegrityError as error:
        raise data_integrity_error() from error
    except DatabaseUnavailableError as error:
        raise database_unavailable() from error


def read_trips(request: Request) -> list[TripRead]:
    database_path, busy_timeout_ms = _database_settings(request)
    return _run_read(
        lambda: queries.list_trips(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
        )
    )


def read_current_trip(request: Request) -> TripRead:
    database_path, busy_timeout_ms = _database_settings(request)
    trips = _run_read(
        lambda: queries.list_trips(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
        )
    )
    if not trips:
        raise not_found("Trip")
    if len(trips) > 1:
        raise conflict(
            "A current trip cannot be selected while multiple trips exist."
        )
    return trips[0]


def read_trip(request: Request, trip_id: UUID) -> TripRead:
    database_path, busy_timeout_ms = _database_settings(request)
    trip = _run_read(
        lambda: queries.get_trip(
            database_path,
            trip_id,
            busy_timeout_ms=busy_timeout_ms,
        )
    )
    if trip is None:
        raise not_found("Trip")
    return trip


def read_trip_days(request: Request, trip_id: UUID) -> list[DayRead]:
    database_path, busy_timeout_ms = _database_settings(request)
    days = _run_read(
        lambda: queries.get_trip_days(
            database_path,
            trip_id,
            busy_timeout_ms=busy_timeout_ms,
        )
    )
    if days is None:
        raise not_found("Trip")
    return days


def read_day(request: Request, day_id: UUID) -> DayRead:
    database_path, busy_timeout_ms = _database_settings(request)
    day = _run_read(
        lambda: queries.get_day(
            database_path,
            day_id,
            busy_timeout_ms=busy_timeout_ms,
        )
    )
    if day is None:
        raise not_found("Day")
    return day


def read_day_itinerary(
    request: Request,
    day_id: UUID,
) -> DayItineraryRead:
    database_path, busy_timeout_ms = _database_settings(request)
    itinerary = _run_read(
        lambda: queries.get_day_itinerary(
            database_path,
            day_id,
            busy_timeout_ms=busy_timeout_ms,
        )
    )
    if itinerary is None:
        raise not_found("Day")
    return itinerary


def read_places(request: Request) -> list[PlaceRead]:
    database_path, busy_timeout_ms = _database_settings(request)
    return _run_read(
        lambda: queries.list_places(
            database_path,
            busy_timeout_ms=busy_timeout_ms,
        )
    )


def read_place(request: Request, place_id: UUID) -> PlaceRead:
    database_path, busy_timeout_ms = _database_settings(request)
    place = _run_read(
        lambda: queries.get_place(
            database_path,
            place_id,
            busy_timeout_ms=busy_timeout_ms,
        )
    )
    if place is None:
        raise not_found("Place")
    return place


def read_itinerary_item(
    request: Request,
    item_id: UUID,
) -> ItineraryItemRead:
    database_path, busy_timeout_ms = _database_settings(request)
    item = _run_read(
        lambda: queries.get_itinerary_item(
            database_path,
            item_id,
            busy_timeout_ms=busy_timeout_ms,
        )
    )
    if item is None:
        raise not_found("Itinerary item")
    return item


def register_read_routes(application: FastAPI) -> None:
    """Register M1 read routes without changing the M0 route-table shape."""

    application.add_api_route(
        "/api/trips",
        read_trips,
        methods=["GET"],
        response_model=list[TripRead],
        responses=DATABASE_ERROR_RESPONSE,
    )
    application.add_api_route(
        "/api/trips/current",
        read_current_trip,
        methods=["GET"],
        response_model=TripRead,
        responses=CURRENT_TRIP_ERROR_RESPONSES,
    )
    application.add_api_route(
        "/api/trips/{trip_id}",
        read_trip,
        methods=["GET"],
        response_model=TripRead,
        responses=RESOURCE_ERROR_RESPONSES,
    )
    application.add_api_route(
        "/api/trips/{trip_id}/days",
        read_trip_days,
        methods=["GET"],
        response_model=list[DayRead],
        responses=RESOURCE_ERROR_RESPONSES,
    )
    application.add_api_route(
        "/api/days/{day_id}",
        read_day,
        methods=["GET"],
        response_model=DayRead,
        responses=RESOURCE_ERROR_RESPONSES,
    )
    application.add_api_route(
        "/api/days/{day_id}/itinerary",
        read_day_itinerary,
        methods=["GET"],
        response_model=DayItineraryRead,
        responses=RESOURCE_ERROR_RESPONSES,
    )
    application.add_api_route(
        "/api/places",
        read_places,
        methods=["GET"],
        response_model=list[PlaceRead],
        responses=DATABASE_ERROR_RESPONSE,
    )
    application.add_api_route(
        "/api/places/{place_id}",
        read_place,
        methods=["GET"],
        response_model=PlaceRead,
        responses=RESOURCE_ERROR_RESPONSES,
    )
    application.add_api_route(
        "/api/itinerary-items/{item_id}",
        read_itinerary_item,
        methods=["GET"],
        response_model=ItineraryItemRead,
        responses=RESOURCE_ERROR_RESPONSES,
    )
