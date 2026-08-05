from __future__ import annotations

from pathlib import Path
from uuid import UUID

from fastapi import FastAPI, Request, Response, status

from app.api.errors import (
    ApiError,
    ErrorResponse,
    conflict,
    data_integrity_error,
    database_unavailable,
    not_found,
)
from app.db import itinerary
from app.db.connection import (
    DatabaseDataIntegrityError,
    DatabaseUnavailableError,
)
from app.models.itinerary import (
    ItineraryItemCreate,
    ItineraryItemUpdate,
    ItineraryMutationRead,
)

MUTATION_ERROR_RESPONSES = {
    404: {
        "model": ErrorResponse,
        "description": "The day, place, or itinerary item does not exist.",
    },
    409: {
        "model": ErrorResponse,
        "description": "A stable create id was reused with different content.",
    },
    422: {
        "model": ErrorResponse,
        "description": "The mutation contains invalid values.",
    },
    500: {
        "model": ErrorResponse,
        "description": "The database could not fulfill the mutation safely.",
    },
}


def _database_settings(request: Request) -> tuple[Path, int]:
    settings = request.app.state.settings
    return settings.database_path, settings.database_busy_timeout_ms


def _validation_error(details: list[dict[str, str]]) -> ApiError:
    return ApiError(
        status_code=422,
        code="validation_error",
        message="The request contains invalid values.",
        details=details,
    )


def _run_mutation(
    operation: itinerary.ItineraryMutationResult,
) -> ItineraryMutationRead:
    return ItineraryMutationRead(
        item=operation.item,
        itinerary=operation.itinerary,
    )


def _translate_mutation_error(error: Exception) -> ApiError:
    if isinstance(error, itinerary.ItineraryMutationNotFoundError):
        return not_found(error.resource_name)
    if isinstance(error, itinerary.ItineraryMutationConflictError):
        return conflict(str(error))
    if isinstance(error, itinerary.ItineraryMutationInputError):
        return _validation_error(error.details)
    if isinstance(error, DatabaseDataIntegrityError):
        return data_integrity_error()
    if isinstance(error, DatabaseUnavailableError):
        return database_unavailable()
    return database_unavailable()


def create_itinerary_item(
    day_id: UUID,
    create: ItineraryItemCreate,
    request: Request,
    response: Response,
) -> ItineraryMutationRead:
    database_path, busy_timeout_ms = _database_settings(request)
    try:
        result = itinerary.create_itinerary_item(
            database_path,
            day_id,
            create,
            busy_timeout_ms=busy_timeout_ms,
        )
    except (
        DatabaseDataIntegrityError,
        DatabaseUnavailableError,
        itinerary.ItineraryMutationConflictError,
        itinerary.ItineraryMutationInputError,
        itinerary.ItineraryMutationNotFoundError,
    ) as error:
        raise _translate_mutation_error(error) from error

    if result.replayed:
        response.status_code = status.HTTP_200_OK
    return _run_mutation(result)


def update_itinerary_item(
    day_id: UUID,
    item_id: UUID,
    update: ItineraryItemUpdate,
    request: Request,
) -> ItineraryMutationRead:
    database_path, busy_timeout_ms = _database_settings(request)
    try:
        result = itinerary.update_itinerary_item(
            database_path,
            day_id,
            item_id,
            update,
            busy_timeout_ms=busy_timeout_ms,
        )
    except (
        DatabaseDataIntegrityError,
        DatabaseUnavailableError,
        itinerary.ItineraryMutationConflictError,
        itinerary.ItineraryMutationInputError,
        itinerary.ItineraryMutationNotFoundError,
    ) as error:
        raise _translate_mutation_error(error) from error
    return _run_mutation(result)


def delete_itinerary_item(
    day_id: UUID,
    item_id: UUID,
    request: Request,
) -> ItineraryMutationRead:
    database_path, busy_timeout_ms = _database_settings(request)
    try:
        result = itinerary.delete_itinerary_item(
            database_path,
            day_id,
            item_id,
            busy_timeout_ms=busy_timeout_ms,
        )
    except (
        DatabaseDataIntegrityError,
        DatabaseUnavailableError,
        itinerary.ItineraryMutationConflictError,
        itinerary.ItineraryMutationInputError,
        itinerary.ItineraryMutationNotFoundError,
    ) as error:
        raise _translate_mutation_error(error) from error
    return _run_mutation(result)


def register_itinerary_routes(application: FastAPI) -> None:
    """Register M2 writes while preserving all frozen M0/M1 routes."""

    application.add_api_route(
        "/api/days/{day_id}/itinerary-items",
        create_itinerary_item,
        methods=["POST"],
        response_model=ItineraryMutationRead,
        status_code=status.HTTP_201_CREATED,
        responses={
            200: {
                "model": ItineraryMutationRead,
                "description": "An identical stable-id create was replayed.",
            },
            **MUTATION_ERROR_RESPONSES,
        },
    )
    application.add_api_route(
        "/api/days/{day_id}/itinerary-items/{item_id}",
        update_itinerary_item,
        methods=["PATCH"],
        response_model=ItineraryMutationRead,
        responses=MUTATION_ERROR_RESPONSES,
    )
    application.add_api_route(
        "/api/days/{day_id}/itinerary-items/{item_id}",
        delete_itinerary_item,
        methods=["DELETE"],
        response_model=ItineraryMutationRead,
        responses=MUTATION_ERROR_RESPONSES,
    )
