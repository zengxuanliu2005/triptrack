from __future__ import annotations

from typing import Any

from fastapi import FastAPI, Request
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response
from pydantic import BaseModel, ConfigDict

BUSINESS_API_PREFIXES = (
    "/api/trips",
    "/api/days",
    "/api/places",
    "/api/itinerary-items",
)


class ErrorBody(BaseModel):
    model_config = ConfigDict(extra="forbid")

    code: str
    message: str
    details: list[dict[str, str]] | None = None
    retryable: bool = False


class ErrorResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")

    error: ErrorBody


class ApiError(Exception):
    def __init__(
        self,
        *,
        status_code: int,
        code: str,
        message: str,
        details: list[dict[str, str]] | None = None,
        retryable: bool = False,
    ) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.body = ErrorBody(
            code=code,
            message=message,
            details=details,
            retryable=retryable,
        )


def not_found(resource_name: str) -> ApiError:
    return ApiError(
        status_code=404,
        code="not_found",
        message=f"{resource_name} not found",
    )


def database_unavailable() -> ApiError:
    return ApiError(
        status_code=500,
        code="database_unavailable",
        message="The itinerary database is currently unavailable.",
        retryable=True,
    )


def data_integrity_error() -> ApiError:
    return ApiError(
        status_code=500,
        code="data_integrity",
        message="Stored itinerary data could not be read safely.",
    )


def conflict(message: str) -> ApiError:
    return ApiError(
        status_code=409,
        code="conflict",
        message=message,
    )


def _is_business_api_path(path: str) -> bool:
    return any(path.startswith(prefix) for prefix in BUSINESS_API_PREFIXES)


def _validation_details(
    exception: RequestValidationError,
) -> list[dict[str, str]]:
    details: list[dict[str, str]] = []
    for error in exception.errors():
        location = ".".join(str(part) for part in error.get("loc", ()))
        details.append(
            {
                "field": location,
                "message": str(error.get("msg", "Invalid value")),
                "type": str(error.get("type", "validation_error")),
            }
        )
    return details


def _error_content(body: ErrorBody) -> dict[str, Any]:
    return ErrorResponse(error=body).model_dump(
        mode="json",
        exclude_none=True,
    )


def register_error_handlers(application: FastAPI) -> None:
    @application.exception_handler(ApiError)
    async def handle_api_error(
        _request: Request,
        exception: ApiError,
    ) -> JSONResponse:
        return JSONResponse(
            status_code=exception.status_code,
            content=_error_content(exception.body),
        )

    @application.exception_handler(RequestValidationError)
    async def handle_validation_error(
        request: Request,
        exception: RequestValidationError,
    ) -> Response:
        if not _is_business_api_path(request.url.path):
            return await request_validation_exception_handler(
                request,
                exception,
            )

        body = ErrorBody(
            code="validation_error",
            message="The request contains invalid values.",
            details=_validation_details(exception),
        )
        return JSONResponse(
            status_code=422,
            content=_error_content(body),
        )
