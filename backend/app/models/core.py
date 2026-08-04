from __future__ import annotations

from datetime import date, datetime, time, timedelta
from enum import StrEnum
from typing import Self
from uuid import UUID

from pydantic import BaseModel, ConfigDict, field_validator, model_validator


class TimeMode(StrEnum):
    FIXED = "fixed"
    SUGGESTED = "suggested"
    FLEXIBLE = "flexible"


class ItineraryStatus(StrEnum):
    PLANNED = "planned"
    COMPLETED = "completed"
    SKIPPED = "skipped"


class Priority(StrEnum):
    CORE = "core"
    OPTIONAL = "optional"


class ApiModel(BaseModel):
    model_config = ConfigDict(extra="forbid")


class TimestampedApiModel(ApiModel):
    created_at: datetime
    updated_at: datetime

    @field_validator("created_at", "updated_at")
    @classmethod
    def timestamps_must_be_timezone_aware(cls, value: datetime) -> datetime:
        if value.tzinfo is None or value.utcoffset() is None:
            raise ValueError("timestamps must include a timezone")
        if value.utcoffset() != timedelta(0):
            raise ValueError("timestamps must use UTC")
        return value

    @model_validator(mode="after")
    def updated_at_must_not_precede_created_at(self) -> Self:
        if self.updated_at < self.created_at:
            raise ValueError("updated_at must not be earlier than created_at")
        return self


class TripRead(TimestampedApiModel):
    id: UUID
    name: str
    summary: str | None
    start_date: date
    end_date: date
    timezone: str


class DayRead(TimestampedApiModel):
    id: UUID
    trip_id: UUID
    date: date
    title: str
    summary: str | None
    position: int
    order_version: int


class PlaceRead(TimestampedApiModel):
    id: UUID
    name: str
    type: str
    address: str | None
    longitude: float | None
    latitude: float | None
    amap_poi_id: str | None
    navigation_note: str | None
    description: str | None
    needs_location_review: bool

    @model_validator(mode="after")
    def coordinates_must_be_paired(self) -> Self:
        if (self.longitude is None) != (self.latitude is None):
            raise ValueError("longitude and latitude must both be set or both be null")
        return self


class ItineraryItemRead(TimestampedApiModel):
    id: UUID
    day_id: UUID
    place_id: UUID | None
    title: str
    item_type: str
    position: int
    planned_start: time | None
    planned_end: time | None
    duration_minutes: int | None
    time_mode: TimeMode
    priority: Priority
    status: ItineraryStatus
    description: str | None
    user_note: str | None
    rating: int | None
    skip_reason: str | None
    actual_duration_minutes: int | None
    place: PlaceRead | None

    @model_validator(mode="after")
    def planned_times_must_be_ordered(self) -> Self:
        if (
            self.planned_start is not None
            and self.planned_end is not None
            and self.planned_start > self.planned_end
        ):
            raise ValueError("planned_start must not be later than planned_end")
        return self


class DayItineraryRead(ApiModel):
    day: DayRead
    order_version: int
    items: list[ItineraryItemRead]
