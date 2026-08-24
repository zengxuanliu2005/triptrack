from __future__ import annotations

import re
from collections.abc import Mapping
from datetime import UTC, date, datetime, time, timedelta
from decimal import Decimal
from enum import StrEnum
from typing import Annotated, Literal, Self
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import (
    BeforeValidator,
    Field,
    ModelWrapValidatorHandler,
    PlainSerializer,
    StringConstraints,
    model_validator,
)

from app.models.core import ApiModel, TimeMode, TimestampedApiModel


class EventCategory(StrEnum):
    TRANSPORT = "transport"
    LODGING = "lodging"
    ACTIVITY = "activity"
    DINING = "dining"
    OTHER = "other"


class EventSubtype(StrEnum):
    FLIGHT = "flight"
    TRAIN = "train"
    FERRY = "ferry"
    LODGING = "lodging"
    ATTRACTION = "attraction"
    CHECK_IN_SPOT = "check_in_spot"
    EXPERIENCE = "experience"
    BREAKFAST = "breakfast"
    LUNCH = "lunch"
    DINNER = "dinner"
    CAFE = "cafe"
    OTHER_DINING = "other_dining"
    OTHER = "other"


_VALID_SUBTYPES_BY_CATEGORY: dict[EventCategory, frozenset[EventSubtype]] = {
    EventCategory.TRANSPORT: frozenset(
        {EventSubtype.FLIGHT, EventSubtype.TRAIN, EventSubtype.FERRY}
    ),
    EventCategory.LODGING: frozenset({EventSubtype.LODGING}),
    EventCategory.ACTIVITY: frozenset(
        {
            EventSubtype.ATTRACTION,
            EventSubtype.CHECK_IN_SPOT,
            EventSubtype.EXPERIENCE,
        }
    ),
    EventCategory.DINING: frozenset(
        {
            EventSubtype.BREAKFAST,
            EventSubtype.LUNCH,
            EventSubtype.DINNER,
            EventSubtype.CAFE,
            EventSubtype.OTHER_DINING,
        }
    ),
    EventCategory.OTHER: frozenset({EventSubtype.OTHER}),
}

_CANONICAL_DATE_PATTERN = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
_CANONICAL_TIME_PATTERN = re.compile(
    r"^(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$"
)
_CANONICAL_TIMESTAMP_PATTERN = re.compile(
    r"^([0-9]{4})-(0[1-9]|1[0-2])-"
    r"(0[1-9]|[12][0-9]|3[01])T"
    r"([01][0-9]|2[0-3]):([0-5][0-9]):([0-5][0-9])\."
    r"([0-9]{3})Z$"
)
_DECIMAL_PATTERN = re.compile(r"^[0-9]+(?:\.[0-9]+)?$")

_CanonicalTimestampJsonInput = Annotated[
    str,
    StringConstraints(pattern=_CANONICAL_TIMESTAMP_PATTERN.pattern),
]
_DecimalJsonInput = Annotated[
    str,
    StringConstraints(pattern=_DECIMAL_PATTERN.pattern),
]


def _require_string(value: object) -> str:
    if not isinstance(value, str):
        raise ValueError("value must be a string")
    return value


def _validate_uuid_input(value: object) -> str | UUID:
    if not isinstance(value, (str, UUID)):
        raise ValueError("UUID must be provided as text or a UUID value")
    return value


def _validate_local_date(value: object) -> date:
    if isinstance(value, datetime):
        raise ValueError("local date must not be a datetime")
    if isinstance(value, date):
        return value
    if not isinstance(value, str) or _CANONICAL_DATE_PATTERN.fullmatch(value) is None:
        raise ValueError("local date must use canonical YYYY-MM-DD")
    try:
        return date.fromisoformat(value)
    except ValueError as error:
        raise ValueError("local date must be a valid calendar date") from error


def _serialize_local_date(value: date) -> str:
    return value.isoformat()


LocalDate = Annotated[
    date,
    BeforeValidator(_validate_local_date),
    PlainSerializer(_serialize_local_date, return_type=str, when_used="json"),
]


def _validate_local_time(value: object) -> time:
    if isinstance(value, time):
        if value.tzinfo is not None or value.microsecond != 0:
            raise ValueError(
                "local time must have second precision without a timezone"
            )
        return value
    if not isinstance(value, str) or _CANONICAL_TIME_PATTERN.fullmatch(value) is None:
        raise ValueError("local time must use canonical HH:MM:SS")
    return time.fromisoformat(value)


def _serialize_local_time(value: time) -> str:
    return value.isoformat(timespec="seconds")


LocalTime = Annotated[
    time,
    BeforeValidator(_validate_local_time),
    PlainSerializer(_serialize_local_time, return_type=str, when_used="json"),
]


def _validate_iana_timezone(value: object) -> str:
    timezone_name = _require_string(value)
    try:
        ZoneInfo(timezone_name)
    except (ValueError, ZoneInfoNotFoundError) as error:
        raise ValueError("timezone must be a valid IANA timezone name") from error
    return timezone_name


IanaTimezone = Annotated[str, BeforeValidator(_validate_iana_timezone)]


def _validate_event_timestamp(value: object) -> datetime:
    if isinstance(value, datetime):
        if value.tzinfo is None or value.utcoffset() is None:
            raise ValueError("Event timestamps must include a timezone")
        if value.utcoffset() != timedelta(0):
            raise ValueError("Event timestamps must use UTC")
        if value.microsecond % 1000 != 0:
            raise ValueError("Event timestamps must have millisecond precision")
        return value

    if not isinstance(value, str):
        raise ValueError(
            "Event timestamps must be canonical timestamp strings or datetimes"
        )
    match = _CANONICAL_TIMESTAMP_PATTERN.fullmatch(value)
    if match is None:
        raise ValueError(
            "Event timestamps must use canonical YYYY-MM-DDTHH:MM:SS.sssZ"
        )

    year, month, day, hour, minute, second, millisecond = (
        int(component) for component in match.groups()
    )
    try:
        return datetime(
            year,
            month,
            day,
            hour,
            minute,
            second,
            microsecond=millisecond * 1000,
            tzinfo=UTC,
        )
    except ValueError as error:
        raise ValueError("Event timestamp must be a valid UTC datetime") from error


def _serialize_event_timestamp(value: datetime) -> str:
    return (
        f"{value.year:04d}-{value.month:02d}-{value.day:02d}T"
        f"{value.hour:02d}:{value.minute:02d}:{value.second:02d}."
        f"{value.microsecond // 1000:03d}Z"
    )


_EventTimestamp = Annotated[
    datetime,
    BeforeValidator(
        _validate_event_timestamp,
        json_schema_input_type=_CanonicalTimestampJsonInput,
    ),
    PlainSerializer(_serialize_event_timestamp, return_type=str, when_used="json"),
]


def _validate_price_amount(value: object) -> Decimal:
    if isinstance(value, Decimal):
        amount = value
    elif isinstance(value, str) and _DECIMAL_PATTERN.fullmatch(value) is not None:
        amount = Decimal(value)
    else:
        raise ValueError("price_amount must be a decimal string or Decimal")

    if not amount.is_finite():
        raise ValueError("price_amount must be finite")
    if amount < 0:
        raise ValueError("price_amount must be non-negative")
    return amount


def _serialize_price_amount(value: Decimal) -> str:
    if value.is_zero():
        value = value.copy_abs()
    return format(value, "f")


PriceAmount = Annotated[
    Decimal,
    BeforeValidator(
        _validate_price_amount,
        json_schema_input_type=_DecimalJsonInput,
    ),
    PlainSerializer(_serialize_price_amount, return_type=str, when_used="json"),
]

CurrencyCode = Annotated[
    str,
    BeforeValidator(_require_string),
    StringConstraints(min_length=3, max_length=3, pattern=r"^[A-Z]{3}$"),
]

_StrictString = Annotated[str, BeforeValidator(_require_string)]


def _validate_business_string(value: object) -> str:
    text = _require_string(value)
    if not text or text.isspace():
        raise ValueError("business string must contain a non-whitespace character")
    return text


_ShortBusinessString = Annotated[
    str,
    BeforeValidator(_validate_business_string),
    StringConstraints(max_length=256),
]
_LongBusinessString = Annotated[
    str,
    BeforeValidator(_validate_business_string),
    StringConstraints(max_length=2000),
]
_ReservationStatus = Annotated[
    Literal[
        "not_required",
        "recommended",
        "required",
        "reserved",
    ],
    BeforeValidator(_require_string),
]


def _validate_persisted_title(value: object) -> str:
    title = _require_string(value)
    if not title.strip(" "):
        raise ValueError("title must not be empty after SQLite trim semantics")
    return title


_PersistedTitle = Annotated[str, BeforeValidator(_validate_persisted_title)]
_UuidValue = Annotated[UUID, BeforeValidator(_validate_uuid_input)]
_EventCategoryValue = Annotated[
    EventCategory,
    BeforeValidator(_require_string),
]
_EventSubtypeValue = Annotated[
    EventSubtype,
    BeforeValidator(_require_string),
]
_PositiveInteger = Annotated[int, Field(strict=True, ge=1)]
_Sha256Fingerprint = Annotated[
    str,
    BeforeValidator(_require_string),
    StringConstraints(
        min_length=64,
        max_length=64,
        pattern=r"^[0-9a-f]{64}$",
    ),
]


def _validate_category_subtype_pair(
    category: EventCategory,
    subtype: EventSubtype,
) -> None:
    if subtype not in _VALID_SUBTYPES_BY_CATEGORY[category]:
        raise ValueError("subtype is not valid for category")


def _validate_price_currency_pair(
    price_amount: Decimal | None,
    currency: str | None,
) -> None:
    if (price_amount is None) != (currency is None):
        raise ValueError(
            "price_amount and currency must both be null or both be provided"
        )


class CommonEventCreate(ApiModel):
    id: _UuidValue
    trip_id: _UuidValue
    category: _EventCategoryValue
    subtype: _EventSubtypeValue
    notes: _StrictString | None = None
    price_amount: PriceAmount | None = None
    currency: CurrencyCode | None = None
    primary_place_id: _UuidValue | None = None
    origin_place_id: _UuidValue | None = None
    destination_place_id: _UuidValue | None = None

    @model_validator(mode="after")
    def category_and_subtype_must_be_compatible(self) -> Self:
        _validate_category_subtype_pair(self.category, self.subtype)
        return self

    @model_validator(mode="after")
    def price_and_currency_must_be_paired(self) -> Self:
        _validate_price_currency_pair(self.price_amount, self.currency)
        return self


class CommonEventUpdate(ApiModel):
    notes: _StrictString | None
    price_amount: PriceAmount | None
    currency: CurrencyCode | None
    primary_place_id: _UuidValue | None
    origin_place_id: _UuidValue | None
    destination_place_id: _UuidValue | None

    @model_validator(mode="after")
    def price_and_currency_must_be_paired(self) -> Self:
        _validate_price_currency_pair(self.price_amount, self.currency)
        return self


class CommonEventPersisted(TimestampedApiModel):
    created_at: _EventTimestamp
    updated_at: _EventTimestamp
    id: _UuidValue
    trip_id: _UuidValue
    category: _EventCategoryValue
    subtype: _EventSubtypeValue
    title: _PersistedTitle
    notes: _StrictString | None
    price_amount: PriceAmount | None
    currency: CurrencyCode | None
    primary_place_id: _UuidValue | None
    origin_place_id: _UuidValue | None
    destination_place_id: _UuidValue | None
    details_schema_version: _PositiveInteger
    version: _PositiveInteger
    create_fingerprint: _Sha256Fingerprint
    create_fingerprint_version: _PositiveInteger

    @model_validator(mode="after")
    def category_and_subtype_must_be_compatible(self) -> Self:
        _validate_category_subtype_pair(self.category, self.subtype)
        return self

    @model_validator(mode="after")
    def price_and_currency_must_be_paired(self) -> Self:
        _validate_price_currency_pair(self.price_amount, self.currency)
        return self


def _resolve_unique_local_instant(
    local_date: date,
    local_time: time,
    timezone_name: str,
) -> int:
    """Resolve one wall-clock endpoint without trusting an input ``time.fold``."""
    naive_local = datetime(
        local_date.year,
        local_date.month,
        local_date.day,
        local_time.hour,
        local_time.minute,
        local_time.second,
    )
    try:
        timezone = ZoneInfo(timezone_name)
        fold_zero_offset = naive_local.replace(
            tzinfo=timezone,
            fold=0,
        ).utcoffset()
        fold_one_offset = naive_local.replace(
            tzinfo=timezone,
            fold=1,
        ).utcoffset()
    except (OSError, OverflowError, ValueError, ZoneInfoNotFoundError) as error:
        raise ValueError("local time could not be resolved in timezone") from error

    if fold_zero_offset is None or fold_one_offset is None:
        raise ValueError("local time could not be resolved in timezone")
    if fold_zero_offset < fold_one_offset:
        raise ValueError("local time is nonexistent in timezone")
    if fold_zero_offset > fold_one_offset:
        raise ValueError("local time is ambiguous in timezone")

    seconds_per_day = 24 * 60 * 60
    local_scalar = (
        (local_date.toordinal() - 1) * seconds_per_day
        + local_time.hour * 60 * 60
        + local_time.minute * 60
        + local_time.second
    )
    offset_seconds = (
        fold_zero_offset.days * seconds_per_day + fold_zero_offset.seconds
    )
    return local_scalar - offset_seconds


class _StrictKindDetailsBase(ApiModel):
    @model_validator(mode="wrap")
    @classmethod
    def raw_kind_must_be_a_string(
        cls,
        value: object,
        handler: ModelWrapValidatorHandler[Self],
    ) -> Self:
        model = handler(value)
        if isinstance(value, Mapping) and "kind" in value:
            _require_string(value["kind"])
        return model


class _TransportDetailsBase(_StrictKindDetailsBase):
    origin_name: _ShortBusinessString
    destination_name: _ShortBusinessString
    departure_date: LocalDate
    departure_time: LocalTime
    arrival_date: LocalDate
    arrival_time: LocalTime
    origin_timezone: IanaTimezone | None = None
    destination_timezone: IanaTimezone | None = None
    booking_reference: _ShortBusinessString | None = None

    @model_validator(mode="after")
    def transport_schedule_must_be_chronological(self) -> Self:
        if self.arrival_date < self.departure_date:
            raise ValueError("arrival_date must not be earlier than departure_date")

        if self.origin_timezone is None or self.destination_timezone is None:
            return self

        departure_instant = _resolve_unique_local_instant(
            self.departure_date,
            self.departure_time,
            self.origin_timezone,
        )
        arrival_instant = _resolve_unique_local_instant(
            self.arrival_date,
            self.arrival_time,
            self.destination_timezone,
        )
        if arrival_instant <= departure_instant:
            raise ValueError("arrival instant must be later than departure instant")
        return self


class FlightDetails(_TransportDetailsBase):
    kind: Literal["flight"]
    flight_number: _ShortBusinessString
    origin_terminal: _ShortBusinessString | None = None
    destination_terminal: _ShortBusinessString | None = None
    gate: _ShortBusinessString | None = None
    seat: _ShortBusinessString | None = None
    cabin: _ShortBusinessString | None = None


class TrainDetails(_TransportDetailsBase):
    kind: Literal["train"]
    train_number: _ShortBusinessString
    carriage: _ShortBusinessString | None = None
    seat: _ShortBusinessString | None = None
    ticket_gate: _ShortBusinessString | None = None


class FerryDetails(_TransportDetailsBase):
    kind: Literal["ferry"]
    service_or_route: _ShortBusinessString
    seat_or_cabin: _ShortBusinessString | None = None


class LodgingDetails(_StrictKindDetailsBase):
    kind: Literal["lodging"]
    name: _ShortBusinessString
    check_in_date: LocalDate
    check_in_time: LocalTime
    check_out_date: LocalDate
    check_out_time: LocalTime
    room_type: _ShortBusinessString | None = None
    booking_reference: _ShortBusinessString | None = None
    phone: _ShortBusinessString | None = None
    check_in_instructions: _LongBusinessString | None = None

    @model_validator(mode="after")
    def lodging_schedule_must_be_chronological(self) -> Self:
        if self.check_out_date < self.check_in_date:
            raise ValueError("check_out_date must not be earlier than check_in_date")
        if (
            self.check_out_date == self.check_in_date
            and self.check_out_time <= self.check_in_time
        ):
            raise ValueError(
                "same-day check_out_time must be later than check_in_time"
            )
        return self


class _ReservationCapableDetailsBase(_StrictKindDetailsBase):
    name: _ShortBusinessString
    date: LocalDate
    arrival_time: LocalTime | None = None
    reservation_status: _ReservationStatus | None = None
    reservation_details: _LongBusinessString | None = None

    @model_validator(mode="after")
    def reservation_details_require_status(self) -> Self:
        if self.reservation_details is not None and self.reservation_status is None:
            raise ValueError(
                "reservation_status is required when reservation_details is provided"
            )
        return self


class _ActivityDetailsBase(_ReservationCapableDetailsBase):
    duration_minutes: _PositiveInteger | None = None


class AttractionDetails(_ActivityDetailsBase):
    kind: Literal["attraction"]


class CheckInSpotDetails(_ActivityDetailsBase):
    kind: Literal["check_in_spot"]


class ExperienceDetails(_ActivityDetailsBase):
    kind: Literal["experience"]


class _DiningDetailsBase(_ReservationCapableDetailsBase):
    recommended_dishes: _LongBusinessString | None = None


class BreakfastDetails(_DiningDetailsBase):
    kind: Literal["breakfast"]


class LunchDetails(_DiningDetailsBase):
    kind: Literal["lunch"]


class DinnerDetails(_DiningDetailsBase):
    kind: Literal["dinner"]


class CafeDetails(_DiningDetailsBase):
    kind: Literal["cafe"]


class OtherDiningDetails(_DiningDetailsBase):
    kind: Literal["other_dining"]


class OtherDetails(_StrictKindDetailsBase):
    kind: Literal["other"]
    name: _ShortBusinessString
    date: LocalDate
    time: LocalTime | None = None
    duration_minutes: _PositiveInteger | None = None


EventDetails = Annotated[
    FlightDetails
    | TrainDetails
    | FerryDetails
    | LodgingDetails
    | AttractionDetails
    | CheckInSpotDetails
    | ExperienceDetails
    | BreakfastDetails
    | LunchDetails
    | DinnerDetails
    | CafeDetails
    | OtherDiningDetails
    | OtherDetails,
    Field(discriminator="kind"),
]


def derive_time_mode(details: EventDetails) -> TimeMode:
    details_type = type(details)

    if details_type in (
        FlightDetails,
        TrainDetails,
        FerryDetails,
        LodgingDetails,
    ):
        return TimeMode.FIXED

    if details_type in (
        AttractionDetails,
        CheckInSpotDetails,
        ExperienceDetails,
        BreakfastDetails,
        LunchDetails,
        DinnerDetails,
        CafeDetails,
        OtherDiningDetails,
    ):
        if details.arrival_time is None:
            return TimeMode.FLEXIBLE
        if details.reservation_status == "reserved":
            return TimeMode.FIXED
        return TimeMode.SUGGESTED

    if details_type is OtherDetails:
        if details.time is None:
            return TimeMode.FLEXIBLE
        return TimeMode.SUGGESTED

    raise TypeError("details must have an exact canonical EventDetails type")
