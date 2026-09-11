from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass
from datetime import date
from typing import Literal
from uuid import UUID

from app.models.core import TimeMode
from app.models.events import (
    AttractionDetails,
    BreakfastDetails,
    CafeDetails,
    CheckInSpotDetails,
    DinnerDetails,
    EventDetails,
    ExperienceDetails,
    FerryDetails,
    FlightDetails,
    LocalTime,
    LodgingDetails,
    LunchDetails,
    OtherDetails,
    OtherDiningDetails,
    TrainDetails,
    derive_time_mode,
)


@dataclass(frozen=True, slots=True)
class ProjectionDescriptor:
    role: Literal["single", "departure", "arrival", "check_in", "check_out"]
    day_id: UUID
    planned_start: LocalTime | None
    planned_end: LocalTime | None
    place_id: UUID | None
    time_mode: TimeMode


_TRANSPORT_DETAILS_TYPES = (FlightDetails, TrainDetails, FerryDetails)
_ACTIVITY_DETAILS_TYPES = (
    AttractionDetails,
    CheckInSpotDetails,
    ExperienceDetails,
)
_DINING_DETAILS_TYPES = (
    BreakfastDetails,
    LunchDetails,
    DinnerDetails,
    CafeDetails,
    OtherDiningDetails,
)
_EXACT_DETAILS_TYPES = (
    *_TRANSPORT_DETAILS_TYPES,
    LodgingDetails,
    *_ACTIVITY_DETAILS_TYPES,
    *_DINING_DETAILS_TYPES,
    OtherDetails,
)


def _required_day_id(
    day_ids_by_date: Mapping[date, UUID],
    anchor_date: date,
) -> UUID:
    try:
        return day_ids_by_date[anchor_date]
    except KeyError as error:
        raise ValueError("projection anchor date has no matching Day") from error


def _lodging_chronology_is_valid(details: LodgingDetails) -> bool:
    return details.check_out_date > details.check_in_date or (
        details.check_out_date == details.check_in_date
        and details.check_out_time > details.check_in_time
    )


def derive_projection_plan(
    details: EventDetails,
    day_ids_by_date: Mapping[date, UUID],
    *,
    primary_place_id: UUID | None,
    origin_place_id: UUID | None,
    destination_place_id: UUID | None,
) -> tuple[ProjectionDescriptor, ...]:
    details_type = type(details)
    if details_type not in _EXACT_DETAILS_TYPES:
        raise TypeError("details must have an exact canonical EventDetails type")

    time_mode = derive_time_mode(details)

    if details_type in _TRANSPORT_DETAILS_TYPES:
        if details.departure_date == details.arrival_date:
            return (
                ProjectionDescriptor(
                    role="single",
                    day_id=_required_day_id(
                        day_ids_by_date,
                        details.departure_date,
                    ),
                    planned_start=details.departure_time,
                    planned_end=None,
                    place_id=origin_place_id,
                    time_mode=time_mode,
                ),
            )

        return (
            ProjectionDescriptor(
                role="departure",
                day_id=_required_day_id(
                    day_ids_by_date,
                    details.departure_date,
                ),
                planned_start=details.departure_time,
                planned_end=None,
                place_id=origin_place_id,
                time_mode=time_mode,
            ),
            ProjectionDescriptor(
                role="arrival",
                day_id=_required_day_id(
                    day_ids_by_date,
                    details.arrival_date,
                ),
                planned_start=details.arrival_time,
                planned_end=None,
                place_id=destination_place_id,
                time_mode=time_mode,
            ),
        )

    if details_type is LodgingDetails:
        if not _lodging_chronology_is_valid(details):
            raise ValueError("lodging check-out must be later than check-in")
        return (
            ProjectionDescriptor(
                role="check_in",
                day_id=_required_day_id(
                    day_ids_by_date,
                    details.check_in_date,
                ),
                planned_start=details.check_in_time,
                planned_end=None,
                place_id=primary_place_id,
                time_mode=time_mode,
            ),
            ProjectionDescriptor(
                role="check_out",
                day_id=_required_day_id(
                    day_ids_by_date,
                    details.check_out_date,
                ),
                planned_start=details.check_out_time,
                planned_end=None,
                place_id=primary_place_id,
                time_mode=time_mode,
            ),
        )

    if details_type in _ACTIVITY_DETAILS_TYPES or details_type in _DINING_DETAILS_TYPES:
        planned_start = details.arrival_time
    else:
        planned_start = details.time

    return (
        ProjectionDescriptor(
            role="single",
            day_id=_required_day_id(day_ids_by_date, details.date),
            planned_start=planned_start,
            planned_end=None,
            place_id=primary_place_id,
            time_mode=time_mode,
        ),
    )
