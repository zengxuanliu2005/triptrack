from __future__ import annotations

import re
from datetime import time
from typing import Annotated, Any, Self
from uuid import UUID

from pydantic import Field, StringConstraints, field_validator, model_validator

from app.models.core import (
    ApiModel,
    DayItineraryRead,
    ItineraryItemRead,
    Priority,
    TimeMode,
)

NonEmptyText = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1),
]
NonNegativeInteger = Annotated[int, Field(strict=True, ge=0)]
CANONICAL_TIME_PATTERN = re.compile(
    r"^(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$"
)


def _canonical_time(value: Any) -> time | None:
    if value is None:
        return None
    if isinstance(value, time):
        if value.tzinfo is None and value.microsecond == 0:
            return value
        raise ValueError("time must use canonical HH:MM:SS without a timezone")
    if not isinstance(value, str) or CANONICAL_TIME_PATTERN.fullmatch(value) is None:
        raise ValueError("time must use canonical HH:MM:SS")
    return time.fromisoformat(value)


class ItineraryItemEditableValues(ApiModel):
    place_id: UUID | None = None
    title: NonEmptyText
    item_type: NonEmptyText
    planned_start: time | None = None
    planned_end: time | None = None
    duration_minutes: NonNegativeInteger | None = None
    time_mode: TimeMode = TimeMode.FLEXIBLE
    priority: Priority = Priority.CORE
    description: str | None = None
    user_note: str | None = None

    @field_validator("planned_start", "planned_end", mode="before")
    @classmethod
    def times_must_be_canonical(cls, value: Any) -> time | None:
        return _canonical_time(value)

    @model_validator(mode="after")
    def planned_times_must_be_ordered(self) -> Self:
        if (
            self.planned_start is not None
            and self.planned_end is not None
            and self.planned_start > self.planned_end
        ):
            raise ValueError("planned_start must not be later than planned_end")
        return self


class ItineraryItemCreate(ItineraryItemEditableValues):
    id: UUID


class ItineraryItemUpdate(ApiModel):
    place_id: UUID | None = None
    title: NonEmptyText | None = None
    item_type: NonEmptyText | None = None
    planned_start: time | None = None
    planned_end: time | None = None
    duration_minutes: NonNegativeInteger | None = None
    time_mode: TimeMode | None = None
    priority: Priority | None = None
    description: str | None = None
    user_note: str | None = None

    @model_validator(mode="before")
    @classmethod
    def require_a_supported_change(cls, value: Any) -> Any:
        if not isinstance(value, dict) or not value:
            raise ValueError("at least one editable field is required")

        non_nullable_fields = {
            "title",
            "item_type",
            "time_mode",
            "priority",
        }
        null_fields = sorted(
            field_name
            for field_name in non_nullable_fields
            if field_name in value and value[field_name] is None
        )
        if null_fields:
            joined_fields = ", ".join(null_fields)
            raise ValueError(f"these fields cannot be null: {joined_fields}")
        return value

    @field_validator("planned_start", "planned_end", mode="before")
    @classmethod
    def times_must_be_canonical(cls, value: Any) -> time | None:
        return _canonical_time(value)


class ItineraryMutationRead(ApiModel):
    item: ItineraryItemRead | None
    itinerary: DayItineraryRead
