from __future__ import annotations

import inspect
from collections.abc import Iterator, Mapping
from dataclasses import MISSING, FrozenInstanceError, fields, is_dataclass
from datetime import date, time
from typing import Literal, get_type_hints
from uuid import UUID

import pytest
from pydantic import BaseModel

from app.event_projections import ProjectionDescriptor, derive_projection_plan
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
)

DATE_ONE = date(2026, 8, 1)
DATE_TWO = date(2026, 8, 2)
DATE_THREE = date(2026, 8, 3)

DAY_ONE = UUID("10000000-0000-4000-8000-000000000001")
DAY_TWO = UUID("10000000-0000-4000-8000-000000000002")
DAY_THREE = UUID("10000000-0000-4000-8000-000000000003")
PRIMARY_PLACE = UUID("20000000-0000-4000-8000-000000000001")
ORIGIN_PLACE = UUID("20000000-0000-4000-8000-000000000002")
DESTINATION_PLACE = UUID("20000000-0000-4000-8000-000000000003")

DAY_IDS = {
    DATE_ONE: DAY_ONE,
    DATE_TWO: DAY_TWO,
}


def _flight_payload(
    *,
    departure_date: date = DATE_ONE,
    departure_time: time = time(8, 15),
    arrival_date: date = DATE_ONE,
    arrival_time: time = time(10, 45),
) -> dict[str, object]:
    return {
        "kind": "flight",
        "flight_number": "MU5731",
        "origin_name": "Kunming Changshui",
        "destination_name": "Dali Fengyi",
        "departure_date": departure_date,
        "departure_time": departure_time,
        "arrival_date": arrival_date,
        "arrival_time": arrival_time,
        "origin_terminal": "T1",
        "destination_terminal": "T2",
        "gate": "A12",
        "seat": "8A",
        "cabin": "Economy",
        "booking_reference": "FLIGHT-BOOKING",
    }


def _train_payload(
    *,
    departure_date: date = DATE_ONE,
    departure_time: time = time(22, 30),
    arrival_date: date = DATE_TWO,
    arrival_time: time = time(6, 10),
) -> dict[str, object]:
    return {
        "kind": "train",
        "train_number": "D8672",
        "origin_name": "Kunming South",
        "destination_name": "Dali",
        "departure_date": departure_date,
        "departure_time": departure_time,
        "arrival_date": arrival_date,
        "arrival_time": arrival_time,
        "origin_timezone": "Asia/Shanghai",
        "destination_timezone": "Asia/Shanghai",
        "carriage": "5",
        "seat": "06A",
        "ticket_gate": "12B",
        "booking_reference": "TRAIN-BOOKING",
    }


def _ferry_payload(
    *,
    departure_date: date = DATE_ONE,
    departure_time: time = time(18, 30),
    arrival_date: date = DATE_ONE,
    arrival_time: time = time(17, 45),
) -> dict[str, object]:
    return {
        "kind": "ferry",
        "service_or_route": "Erhai Route 2",
        "origin_name": "Caicun Pier",
        "destination_name": "Longkan Pier",
        "departure_date": departure_date,
        "departure_time": departure_time,
        "arrival_date": arrival_date,
        "arrival_time": arrival_time,
        "seat_or_cabin": "Deck A",
        "booking_reference": "FERRY-BOOKING",
    }


def _lodging_payload(
    *,
    check_in_date: date = DATE_ONE,
    check_in_time: time = time(15, 0),
    check_out_date: date = DATE_TWO,
    check_out_time: time = time(11, 0),
) -> dict[str, object]:
    return {
        "kind": "lodging",
        "name": "Dali Courtyard",
        "check_in_date": check_in_date,
        "check_in_time": check_in_time,
        "check_out_date": check_out_date,
        "check_out_time": check_out_time,
        "room_type": "Family room",
        "booking_reference": "HOTEL-BOOKING",
        "phone": "+86 123 4567 8901",
        "check_in_instructions": "Ask at the courtyard desk.",
    }


def _attraction_payload(
    *,
    arrival_time: time | None = time(9, 0),
    reservation_status: str | None = "reserved",
    duration_minutes: int | None = 120,
) -> dict[str, object]:
    payload: dict[str, object] = {
        "kind": "attraction",
        "name": "Stone Forest",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "duration_minutes": duration_minutes,
        "reservation_status": reservation_status,
    }
    if reservation_status is not None:
        payload["reservation_details"] = "East entrance"
    return payload


def _check_in_spot_payload(
    *,
    arrival_time: time | None = time(10, 20),
    reservation_status: str | None = "recommended",
    duration_minutes: int | None = 45,
) -> dict[str, object]:
    payload: dict[str, object] = {
        "kind": "check_in_spot",
        "name": "Erhai Viewpoint",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "duration_minutes": duration_minutes,
        "reservation_status": reservation_status,
    }
    if reservation_status is not None:
        payload["reservation_details"] = "Use the upper platform"
    return payload


def _experience_payload(
    *,
    arrival_time: time | None = None,
    reservation_status: str | None = "reserved",
    duration_minutes: int | None = 90,
) -> dict[str, object]:
    payload: dict[str, object] = {
        "kind": "experience",
        "name": "Tea Workshop",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "duration_minutes": duration_minutes,
        "reservation_status": reservation_status,
    }
    if reservation_status is not None:
        payload["reservation_details"] = "Call before arrival"
    return payload


def _breakfast_payload(
    *,
    arrival_time: time | None = time(7, 30),
    reservation_status: str | None = "reserved",
) -> dict[str, object]:
    payload: dict[str, object] = {
        "kind": "breakfast",
        "name": "Rice Noodles",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "reservation_status": reservation_status,
        "recommended_dishes": "Small-pot rice noodles",
    }
    if reservation_status is not None:
        payload["reservation_details"] = "Table by the window"
    return payload


def _lunch_payload(
    *,
    arrival_time: time | None = time(12, 10),
    reservation_status: str | None = None,
) -> dict[str, object]:
    return {
        "kind": "lunch",
        "name": "Courtyard Lunch",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "reservation_status": reservation_status,
        "recommended_dishes": "Mushrooms and vegetables",
    }


def _dinner_payload(
    *,
    arrival_time: time | None = None,
    reservation_status: str | None = "reserved",
) -> dict[str, object]:
    payload: dict[str, object] = {
        "kind": "dinner",
        "name": "Lake Dinner",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "reservation_status": reservation_status,
        "recommended_dishes": "Fish and local vegetables",
    }
    if reservation_status is not None:
        payload["reservation_details"] = "Terrace booking"
    return payload


def _cafe_payload(
    *,
    arrival_time: time | None = time(15, 45),
    reservation_status: str | None = "required",
) -> dict[str, object]:
    payload: dict[str, object] = {
        "kind": "cafe",
        "name": "Mountain Cafe",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "reservation_status": reservation_status,
        "recommended_dishes": "Pour-over coffee",
    }
    if reservation_status is not None:
        payload["reservation_details"] = "Ask for the quiet room"
    return payload


def _other_dining_payload(
    *,
    arrival_time: time | None = None,
    reservation_status: str | None = None,
) -> dict[str, object]:
    return {
        "kind": "other_dining",
        "name": "Night Market Snack",
        "date": DATE_ONE,
        "arrival_time": arrival_time,
        "reservation_status": reservation_status,
        "recommended_dishes": "Grilled tofu",
    }


def _other_payload(
    *,
    event_time: time | None = time(14, 25),
    duration_minutes: int | None = 30,
) -> dict[str, object]:
    return {
        "kind": "other",
        "name": "Luggage Storage",
        "date": DATE_ONE,
        "time": event_time,
        "duration_minutes": duration_minutes,
    }


BASELINE_CASES = (
    pytest.param(
        "flight",
        FlightDetails,
        _flight_payload(),
        (
            ("single", DAY_ONE, time(8, 15), None, ORIGIN_PLACE, TimeMode("fixed")),
        ),
        id="flight",
    ),
    pytest.param(
        "train",
        TrainDetails,
        _train_payload(),
        (
            (
                "departure",
                DAY_ONE,
                time(22, 30),
                None,
                ORIGIN_PLACE,
                TimeMode("fixed"),
            ),
            (
                "arrival",
                DAY_TWO,
                time(6, 10),
                None,
                DESTINATION_PLACE,
                TimeMode("fixed"),
            ),
        ),
        id="train",
    ),
    pytest.param(
        "ferry",
        FerryDetails,
        _ferry_payload(),
        (
            (
                "single",
                DAY_ONE,
                time(18, 30),
                None,
                ORIGIN_PLACE,
                TimeMode("fixed"),
            ),
        ),
        id="ferry",
    ),
    pytest.param(
        "lodging",
        LodgingDetails,
        _lodging_payload(),
        (
            (
                "check_in",
                DAY_ONE,
                time(15, 0),
                None,
                PRIMARY_PLACE,
                TimeMode("fixed"),
            ),
            (
                "check_out",
                DAY_TWO,
                time(11, 0),
                None,
                PRIMARY_PLACE,
                TimeMode("fixed"),
            ),
        ),
        id="lodging",
    ),
    pytest.param(
        "attraction",
        AttractionDetails,
        _attraction_payload(),
        (
            (
                "single",
                DAY_ONE,
                time(9, 0),
                None,
                PRIMARY_PLACE,
                TimeMode("fixed"),
            ),
        ),
        id="attraction",
    ),
    pytest.param(
        "check-in-spot",
        CheckInSpotDetails,
        _check_in_spot_payload(),
        (
            (
                "single",
                DAY_ONE,
                time(10, 20),
                None,
                PRIMARY_PLACE,
                TimeMode("suggested"),
            ),
        ),
        id="check-in-spot",
    ),
    pytest.param(
        "experience",
        ExperienceDetails,
        _experience_payload(),
        (
            (
                "single",
                DAY_ONE,
                None,
                None,
                PRIMARY_PLACE,
                TimeMode("flexible"),
            ),
        ),
        id="experience",
    ),
    pytest.param(
        "breakfast",
        BreakfastDetails,
        _breakfast_payload(),
        (
            (
                "single",
                DAY_ONE,
                time(7, 30),
                None,
                PRIMARY_PLACE,
                TimeMode("fixed"),
            ),
        ),
        id="breakfast",
    ),
    pytest.param(
        "lunch",
        LunchDetails,
        _lunch_payload(),
        (
            (
                "single",
                DAY_ONE,
                time(12, 10),
                None,
                PRIMARY_PLACE,
                TimeMode("suggested"),
            ),
        ),
        id="lunch",
    ),
    pytest.param(
        "dinner",
        DinnerDetails,
        _dinner_payload(),
        (
            (
                "single",
                DAY_ONE,
                None,
                None,
                PRIMARY_PLACE,
                TimeMode("flexible"),
            ),
        ),
        id="dinner",
    ),
    pytest.param(
        "cafe",
        CafeDetails,
        _cafe_payload(),
        (
            (
                "single",
                DAY_ONE,
                time(15, 45),
                None,
                PRIMARY_PLACE,
                TimeMode("suggested"),
            ),
        ),
        id="cafe",
    ),
    pytest.param(
        "other-dining",
        OtherDiningDetails,
        _other_dining_payload(),
        (
            (
                "single",
                DAY_ONE,
                None,
                None,
                PRIMARY_PLACE,
                TimeMode("flexible"),
            ),
        ),
        id="other-dining",
    ),
    pytest.param(
        "other",
        OtherDetails,
        _other_payload(),
        (
            (
                "single",
                DAY_ONE,
                time(14, 25),
                None,
                PRIMARY_PLACE,
                TimeMode("suggested"),
            ),
        ),
        id="other",
    ),
)


def _values(
    plan: tuple[ProjectionDescriptor, ...],
) -> tuple[tuple[object, ...], ...]:
    return tuple(
        (
            descriptor.role,
            descriptor.day_id,
            descriptor.planned_start,
            descriptor.planned_end,
            descriptor.place_id,
            descriptor.time_mode,
        )
        for descriptor in plan
    )


def _derive(
    details: EventDetails,
    day_ids_by_date: Mapping[date, UUID] = DAY_IDS,
    *,
    primary_place_id: UUID | None = PRIMARY_PLACE,
    origin_place_id: UUID | None = ORIGIN_PLACE,
    destination_place_id: UUID | None = DESTINATION_PLACE,
) -> tuple[ProjectionDescriptor, ...]:
    return derive_projection_plan(
        details,
        day_ids_by_date,
        primary_place_id=primary_place_id,
        origin_place_id=origin_place_id,
        destination_place_id=destination_place_id,
    )


class _ReadOnlyDayMapping(Mapping[date, UUID]):
    def __init__(self, values: Mapping[date, UUID]) -> None:
        self._values = dict(values)

    def __getitem__(self, key: date) -> UUID:
        return self._values[key]

    def __iter__(self) -> Iterator[date]:
        return iter(self._values)

    def __len__(self) -> int:
        return len(self._values)


class _ForeignDetails(BaseModel):
    kind: str


def test_projection_descriptor_has_exact_immutable_slotted_contract() -> None:
    assert is_dataclass(ProjectionDescriptor)
    descriptor_fields = fields(ProjectionDescriptor)
    assert [field.name for field in descriptor_fields] == [
        "role",
        "day_id",
        "planned_start",
        "planned_end",
        "place_id",
        "time_mode",
    ]
    assert all(field.default is MISSING for field in descriptor_fields)
    assert all(field.default_factory is MISSING for field in descriptor_fields)
    assert ProjectionDescriptor.__slots__ == (
        "role",
        "day_id",
        "planned_start",
        "planned_end",
        "place_id",
        "time_mode",
    )

    expected_role_hint = Literal[
        "single",
        "departure",
        "arrival",
        "check_in",
        "check_out",
    ]
    assert get_type_hints(ProjectionDescriptor, include_extras=True) == {
        "role": expected_role_hint,
        "day_id": UUID,
        "planned_start": LocalTime | None,
        "planned_end": LocalTime | None,
        "place_id": UUID | None,
        "time_mode": TimeMode,
    }

    descriptor = ProjectionDescriptor(
        role="single",
        day_id=DAY_ONE,
        planned_start=time(8, 0),
        planned_end=None,
        place_id=PRIMARY_PLACE,
        time_mode=TimeMode("fixed"),
    )
    assert not hasattr(descriptor, "__dict__")
    with pytest.raises(FrozenInstanceError):
        descriptor.role = "arrival"
    with pytest.raises((FrozenInstanceError, TypeError, AttributeError)):
        descriptor.unexpected = "value"


def test_projection_descriptor_constructor_is_not_a_runtime_schema() -> None:
    descriptor = ProjectionDescriptor(
        role="not-a-role",
        day_id="not-a-uuid",
        planned_start="not-a-time",
        planned_end=object(),
        place_id=123,
        time_mode="not-a-time-mode",
    )

    assert descriptor.role == "not-a-role"
    assert descriptor.day_id == "not-a-uuid"
    assert descriptor.planned_start == "not-a-time"
    assert descriptor.place_id == 123
    assert descriptor.time_mode == "not-a-time-mode"


def test_derive_projection_plan_has_exact_signature_and_resolved_hints() -> None:
    signature = inspect.signature(derive_projection_plan)
    assert list(signature.parameters) == [
        "details",
        "day_ids_by_date",
        "primary_place_id",
        "origin_place_id",
        "destination_place_id",
    ]

    details_parameter = signature.parameters["details"]
    mapping_parameter = signature.parameters["day_ids_by_date"]
    assert details_parameter.kind is inspect.Parameter.POSITIONAL_OR_KEYWORD
    assert mapping_parameter.kind is inspect.Parameter.POSITIONAL_OR_KEYWORD
    assert details_parameter.default is inspect.Parameter.empty
    assert mapping_parameter.default is inspect.Parameter.empty

    for name in (
        "primary_place_id",
        "origin_place_id",
        "destination_place_id",
    ):
        parameter = signature.parameters[name]
        assert parameter.kind is inspect.Parameter.KEYWORD_ONLY
        assert parameter.default is inspect.Parameter.empty

    assert get_type_hints(derive_projection_plan, include_extras=True) == {
        "details": EventDetails,
        "day_ids_by_date": Mapping[date, UUID],
        "primary_place_id": UUID | None,
        "origin_place_id": UUID | None,
        "destination_place_id": UUID | None,
        "return": tuple[ProjectionDescriptor, ...],
    }

    details = AttractionDetails.model_validate(_attraction_payload())
    positional = derive_projection_plan(
        details,
        DAY_IDS,
        primary_place_id=PRIMARY_PLACE,
        origin_place_id=ORIGIN_PLACE,
        destination_place_id=DESTINATION_PLACE,
    )
    keyword = derive_projection_plan(
        details=details,
        day_ids_by_date=DAY_IDS,
        primary_place_id=PRIMARY_PLACE,
        origin_place_id=ORIGIN_PLACE,
        destination_place_id=DESTINATION_PLACE,
    )
    assert positional == keyword


@pytest.mark.parametrize(
    "missing_place_argument",
    ("primary_place_id", "origin_place_id", "destination_place_id"),
)
def test_each_place_argument_must_be_explicitly_provided(
    missing_place_argument: str,
) -> None:
    details = AttractionDetails.model_validate(_attraction_payload())
    place_arguments = {
        "primary_place_id": None,
        "origin_place_id": None,
        "destination_place_id": None,
    }
    del place_arguments[missing_place_argument]

    with pytest.raises(TypeError):
        derive_projection_plan(details, DAY_IDS, **place_arguments)


@pytest.mark.parametrize(
    "mapping_factory",
    (dict, _ReadOnlyDayMapping),
    ids=("dict", "custom-read-only-mapping"),
)
def test_dict_and_non_dict_mapping_are_accepted_without_mutation(
    mapping_factory: type[dict[date, UUID]] | type[_ReadOnlyDayMapping],
) -> None:
    mapping = mapping_factory(DAY_IDS)
    before = dict(mapping)
    details = TrainDetails.model_validate(_train_payload())

    result = _derive(details, mapping)

    assert [descriptor.role for descriptor in result] == ["departure", "arrival"]
    assert [descriptor.day_id for descriptor in result] == [DAY_ONE, DAY_TWO]
    assert dict(mapping) == before


@pytest.mark.parametrize(
    ("name", "model_type", "payload", "expected"),
    BASELINE_CASES,
)
def test_all_thirteen_exact_details_have_test_owned_projection_plan(
    name: str,
    model_type: type[BaseModel],
    payload: dict[str, object],
    expected: tuple[tuple[object, ...], ...],
) -> None:
    del name
    details = model_type.model_validate(dict(payload))

    result = _derive(details)

    assert type(result) is tuple
    assert all(type(descriptor) is ProjectionDescriptor for descriptor in result)
    assert _values(result) == expected
    assert all(descriptor.planned_end is None for descriptor in result)
    assert {descriptor.role for descriptor in result} <= {
        "single",
        "departure",
        "arrival",
        "check_in",
        "check_out",
    }


@pytest.mark.parametrize(
    ("model_type", "payload", "expected"),
    (
        pytest.param(
            FlightDetails,
            _flight_payload(),
            (("single", DAY_ONE, time(8, 15), ORIGIN_PLACE),),
            id="flight-same-day",
        ),
        pytest.param(
            FlightDetails,
            _flight_payload(arrival_date=DATE_TWO),
            (
                ("departure", DAY_ONE, time(8, 15), ORIGIN_PLACE),
                ("arrival", DAY_TWO, time(10, 45), DESTINATION_PLACE),
            ),
            id="flight-cross-day",
        ),
        pytest.param(
            TrainDetails,
            _train_payload(arrival_date=DATE_ONE, arrival_time=time(23, 10)),
            (("single", DAY_ONE, time(22, 30), ORIGIN_PLACE),),
            id="train-same-day",
        ),
        pytest.param(
            TrainDetails,
            _train_payload(),
            (
                ("departure", DAY_ONE, time(22, 30), ORIGIN_PLACE),
                ("arrival", DAY_TWO, time(6, 10), DESTINATION_PLACE),
            ),
            id="train-cross-day",
        ),
        pytest.param(
            FerryDetails,
            _ferry_payload(),
            (("single", DAY_ONE, time(18, 30), ORIGIN_PLACE),),
            id="ferry-same-day",
        ),
        pytest.param(
            FerryDetails,
            _ferry_payload(arrival_date=DATE_TWO),
            (
                ("departure", DAY_ONE, time(18, 30), ORIGIN_PLACE),
                ("arrival", DAY_TWO, time(17, 45), DESTINATION_PLACE),
            ),
            id="ferry-cross-day",
        ),
    ),
)
def test_each_transport_has_same_day_and_cross_day_projection_cases(
    model_type: type[BaseModel],
    payload: dict[str, object],
    expected: tuple[tuple[object, ...], ...],
) -> None:
    details = model_type.model_validate(payload)

    result = _derive(details)

    assert tuple(
        (
            descriptor.role,
            descriptor.day_id,
            descriptor.planned_start,
            descriptor.place_id,
        )
        for descriptor in result
    ) == expected
    assert all(descriptor.planned_end is None for descriptor in result)
    assert all(descriptor.time_mode is TimeMode.FIXED for descriptor in result)


def test_transport_split_uses_endpoint_local_dates_not_utc_dates() -> None:
    same_local_date_payload = _flight_payload(
        departure_date=date(2026, 1, 15),
        departure_time=time(8, 0),
        arrival_date=date(2026, 1, 15),
        arrival_time=time(17, 0),
    )
    same_local_date_payload.update(
        origin_timezone="Asia/Shanghai",
        destination_timezone="America/Los_Angeles",
    )
    same_day = FlightDetails.model_validate(same_local_date_payload)
    same_day_plan = _derive(
        same_day,
        {date(2026, 1, 15): DAY_ONE},
    )
    assert [(item.role, item.day_id) for item in same_day_plan] == [
        ("single", DAY_ONE),
    ]

    same_utc_date_payload = _flight_payload(
        departure_date=date(2026, 1, 15),
        departure_time=time(23, 30),
        arrival_date=date(2026, 1, 16),
        arrival_time=time(16, 30),
    )
    same_utc_date_payload.update(
        origin_timezone="America/Los_Angeles",
        destination_timezone="Asia/Shanghai",
    )
    cross_day = FlightDetails.model_validate(same_utc_date_payload)
    cross_day_plan = _derive(
        cross_day,
        {
            date(2026, 1, 15): DAY_ONE,
            date(2026, 1, 16): DAY_TWO,
        },
    )
    assert [(item.role, item.day_id) for item in cross_day_plan] == [
        ("departure", DAY_ONE),
        ("arrival", DAY_TWO),
    ]


@pytest.mark.parametrize(
    ("payload", "expected"),
    (
        pytest.param(
            _lodging_payload(
                check_out_date=DATE_ONE,
                check_out_time=time(18, 0),
            ),
            (
                ("check_in", DAY_ONE, time(15, 0)),
                ("check_out", DAY_ONE, time(18, 0)),
            ),
            id="same-day",
        ),
        pytest.param(
            _lodging_payload(),
            (
                ("check_in", DAY_ONE, time(15, 0)),
                ("check_out", DAY_TWO, time(11, 0)),
            ),
            id="cross-day",
        ),
    ),
)
def test_lodging_always_has_ordered_check_in_and_check_out_descriptors(
    payload: dict[str, object],
    expected: tuple[tuple[object, ...], ...],
) -> None:
    details = LodgingDetails.model_validate(payload)

    result = _derive(details)

    assert tuple(
        (descriptor.role, descriptor.day_id, descriptor.planned_start)
        for descriptor in result
    ) == expected
    assert all(descriptor.planned_end is None for descriptor in result)
    assert all(descriptor.place_id == PRIMARY_PLACE for descriptor in result)
    assert all(descriptor.time_mode is TimeMode.FIXED for descriptor in result)


@pytest.mark.parametrize(
    ("check_out_date", "check_out_time"),
    (
        pytest.param(DATE_ONE, time(14, 59), id="same-day-earlier"),
        pytest.param(DATE_ONE, time(15, 0), id="same-day-equal"),
        pytest.param(date(2026, 7, 31), time(16, 0), id="earlier-date"),
    ),
)
def test_lodging_defensively_rejects_malformed_exact_class_chronology(
    check_out_date: date,
    check_out_time: time,
) -> None:
    # Deliberate D-041 defensive-only probe outside normal validated input.
    malformed = LodgingDetails.model_construct(
        kind="lodging",
        name="Malformed defensive probe",
        check_in_date=DATE_ONE,
        check_in_time=time(15, 0),
        check_out_date=check_out_date,
        check_out_time=check_out_time,
    )

    with pytest.raises(ValueError):
        _derive(malformed)


@pytest.mark.parametrize(
    ("model_type", "payload", "expected_start", "expected_mode"),
    (
        pytest.param(
            AttractionDetails,
            _attraction_payload(),
            time(9, 0),
            TimeMode.FIXED,
            id="attraction",
        ),
        pytest.param(
            CheckInSpotDetails,
            _check_in_spot_payload(),
            time(10, 20),
            TimeMode.SUGGESTED,
            id="check-in-spot",
        ),
        pytest.param(
            ExperienceDetails,
            _experience_payload(
                arrival_time=time(11, 40),
                reservation_status=None,
            ),
            time(11, 40),
            TimeMode.SUGGESTED,
            id="experience",
        ),
        pytest.param(
            BreakfastDetails,
            _breakfast_payload(),
            time(7, 30),
            TimeMode.FIXED,
            id="breakfast",
        ),
        pytest.param(
            LunchDetails,
            _lunch_payload(),
            time(12, 10),
            TimeMode.SUGGESTED,
            id="lunch",
        ),
        pytest.param(
            DinnerDetails,
            _dinner_payload(arrival_time=time(19, 15)),
            time(19, 15),
            TimeMode.FIXED,
            id="dinner",
        ),
        pytest.param(
            CafeDetails,
            _cafe_payload(),
            time(15, 45),
            TimeMode.SUGGESTED,
            id="cafe",
        ),
        pytest.param(
            OtherDiningDetails,
            _other_dining_payload(arrival_time=time(21, 0)),
            time(21, 0),
            TimeMode.SUGGESTED,
            id="other-dining",
        ),
        pytest.param(
            OtherDetails,
            _other_payload(),
            time(14, 25),
            TimeMode.SUGGESTED,
            id="other",
        ),
    ),
)
def test_each_activity_dining_and_other_type_uses_its_local_time(
    model_type: type[BaseModel],
    payload: dict[str, object],
    expected_start: time,
    expected_mode: TimeMode,
) -> None:
    details = model_type.model_validate(payload)

    result = _derive(details)

    assert _values(result) == (
        (
            "single",
            DAY_ONE,
            expected_start,
            None,
            PRIMARY_PLACE,
            expected_mode,
        ),
    )


@pytest.mark.parametrize(
    ("model_type", "payload"),
    (
        pytest.param(
            AttractionDetails,
            _attraction_payload(arrival_time=None, reservation_status=None),
            id="activity",
        ),
        pytest.param(
            BreakfastDetails,
            _breakfast_payload(arrival_time=None, reservation_status=None),
            id="dining",
        ),
        pytest.param(
            OtherDetails,
            _other_payload(event_time=None),
            id="other",
        ),
    ),
)
def test_representative_absent_times_are_flexible(
    model_type: type[BaseModel],
    payload: dict[str, object],
) -> None:
    details = model_type.model_validate(payload)

    result = _derive(details)

    assert _values(result) == (
        ("single", DAY_ONE, None, None, PRIMARY_PLACE, TimeMode.FLEXIBLE),
    )


ABSENT_TIME_CASES = (
    pytest.param(
        AttractionDetails,
        _attraction_payload(
            arrival_time=None,
            reservation_status=None,
            duration_minutes=None,
        ),
        id="attraction",
    ),
    pytest.param(
        CheckInSpotDetails,
        _check_in_spot_payload(
            arrival_time=None,
            reservation_status=None,
            duration_minutes=None,
        ),
        id="check-in-spot",
    ),
    pytest.param(
        ExperienceDetails,
        _experience_payload(
            arrival_time=None,
            reservation_status=None,
            duration_minutes=None,
        ),
        id="experience",
    ),
    pytest.param(
        BreakfastDetails,
        _breakfast_payload(arrival_time=None, reservation_status=None),
        id="breakfast",
    ),
    pytest.param(
        LunchDetails,
        _lunch_payload(arrival_time=None, reservation_status=None),
        id="lunch",
    ),
    pytest.param(
        DinnerDetails,
        _dinner_payload(arrival_time=None, reservation_status=None),
        id="dinner",
    ),
    pytest.param(
        CafeDetails,
        _cafe_payload(arrival_time=None, reservation_status=None),
        id="cafe",
    ),
    pytest.param(
        OtherDiningDetails,
        _other_dining_payload(arrival_time=None, reservation_status=None),
        id="other-dining",
    ),
    pytest.param(
        OtherDetails,
        _other_payload(event_time=None, duration_minutes=None),
        id="other",
    ),
)


@pytest.mark.parametrize(("model_type", "payload"), ABSENT_TIME_CASES)
def test_all_nine_activity_dining_and_other_absent_times_are_flexible(
    model_type: type[BaseModel],
    payload: dict[str, object],
) -> None:
    details = model_type.model_validate(payload)

    result = _derive(details)

    assert _values(result) == (
        ("single", DAY_ONE, None, None, PRIMARY_PLACE, TimeMode.FLEXIBLE),
    )


@pytest.mark.parametrize(
    ("model_type", "payload"),
    tuple(
        pytest.param(
            AttractionDetails,
            _attraction_payload(
                arrival_time=None,
                reservation_status=None,
                duration_minutes=duration,
            ),
            id=f"activity-duration-{duration}",
        )
        for duration in (None, 180, 10**30)
    )
    + tuple(
        pytest.param(
            OtherDetails,
            _other_payload(event_time=None, duration_minutes=duration),
            id=f"other-duration-{duration}",
        )
        for duration in (None, 180, 10**30)
    ),
)
def test_no_time_duration_is_schedule_irrelevant(
    model_type: type[BaseModel],
    payload: dict[str, object],
) -> None:
    details = model_type.model_validate(payload)

    result = _derive(details)

    assert _values(result) == (
        ("single", DAY_ONE, None, None, PRIMARY_PLACE, TimeMode.FLEXIBLE),
    )


@pytest.mark.parametrize("duration_minutes", (None, 180, 10**30))
def test_present_activity_duration_is_full_tuple_irrelevant(
    duration_minutes: int | None,
) -> None:
    details = ExperienceDetails.model_validate(
        _experience_payload(
            arrival_time=time(23, 30),
            reservation_status=None,
            duration_minutes=duration_minutes,
        )
    )

    result = _derive(details)

    assert _values(result) == (
        (
            "single",
            DAY_ONE,
            time(23, 30),
            None,
            PRIMARY_PLACE,
            TimeMode.SUGGESTED,
        ),
    )


def test_present_activity_duration_variants_have_equal_complete_tuples() -> None:
    results = tuple(
        _derive(
            ExperienceDetails.model_validate(
                _experience_payload(
                    arrival_time=time(23, 30),
                    reservation_status=None,
                    duration_minutes=duration_minutes,
                )
            )
        )
        for duration_minutes in (None, 180, 10**30)
    )

    assert results[0] == results[1] == results[2]


@pytest.mark.parametrize("duration_minutes", (None, 180, 10**30))
def test_present_other_duration_is_full_tuple_irrelevant(
    duration_minutes: int | None,
) -> None:
    details = OtherDetails.model_validate(
        _other_payload(event_time=time(23, 30), duration_minutes=duration_minutes)
    )

    result = _derive(details)

    assert _values(result) == (
        (
            "single",
            DAY_ONE,
            time(23, 30),
            None,
            PRIMARY_PLACE,
            TimeMode.SUGGESTED,
        ),
    )


def test_present_other_duration_variants_have_equal_complete_tuples() -> None:
    results = tuple(
        _derive(
            OtherDetails.model_validate(
                _other_payload(
                    event_time=time(23, 30),
                    duration_minutes=duration_minutes,
                )
            )
        )
        for duration_minutes in (None, 180, 10**30)
    )

    assert results[0] == results[1] == results[2]


@pytest.mark.parametrize(
    ("model_type", "payload"),
    (
        pytest.param(
            AttractionDetails,
            _attraction_payload(
                arrival_time=time(23, 30),
                reservation_status=None,
                duration_minutes=180,
            ),
            id="activity-180",
        ),
        pytest.param(
            AttractionDetails,
            _attraction_payload(
                arrival_time=time(23, 30),
                reservation_status=None,
                duration_minutes=10**30,
            ),
            id="activity-large",
        ),
        pytest.param(
            OtherDetails,
            _other_payload(event_time=time(23, 30), duration_minutes=180),
            id="other-180",
        ),
        pytest.param(
            OtherDetails,
            _other_payload(event_time=time(23, 30), duration_minutes=10**30),
            id="other-large",
        ),
    ),
)
def test_cross_midnight_like_durations_do_not_roll_or_derive_an_end(
    model_type: type[BaseModel],
    payload: dict[str, object],
) -> None:
    details = model_type.model_validate(payload)

    result = _derive(details)

    assert len(result) == 1
    assert result[0].role == "single"
    assert result[0].day_id == DAY_ONE
    assert result[0].planned_start == time(23, 30)
    assert result[0].planned_end is None


@pytest.mark.parametrize(
    ("name", "model_type", "payload", "expected_count"),
    (
        pytest.param("flight", FlightDetails, _flight_payload(), 1, id="flight"),
        pytest.param("train", TrainDetails, _train_payload(), 2, id="train"),
        pytest.param("ferry", FerryDetails, _ferry_payload(), 1, id="ferry"),
        pytest.param(
            "lodging",
            LodgingDetails,
            _lodging_payload(),
            2,
            id="lodging",
        ),
        pytest.param(
            "attraction",
            AttractionDetails,
            _attraction_payload(),
            1,
            id="attraction",
        ),
        pytest.param(
            "check-in-spot",
            CheckInSpotDetails,
            _check_in_spot_payload(),
            1,
            id="check-in-spot",
        ),
        pytest.param(
            "experience",
            ExperienceDetails,
            _experience_payload(),
            1,
            id="experience",
        ),
        pytest.param(
            "breakfast",
            BreakfastDetails,
            _breakfast_payload(),
            1,
            id="breakfast",
        ),
        pytest.param("lunch", LunchDetails, _lunch_payload(), 1, id="lunch"),
        pytest.param(
            "dinner",
            DinnerDetails,
            _dinner_payload(),
            1,
            id="dinner",
        ),
        pytest.param("cafe", CafeDetails, _cafe_payload(), 1, id="cafe"),
        pytest.param(
            "other-dining",
            OtherDiningDetails,
            _other_dining_payload(),
            1,
            id="other-dining",
        ),
        pytest.param("other", OtherDetails, _other_payload(), 1, id="other"),
    ),
)
def test_applicable_place_none_is_preserved_for_every_exact_detail_type(
    name: str,
    model_type: type[BaseModel],
    payload: dict[str, object],
    expected_count: int,
) -> None:
    del name
    details = model_type.model_validate(payload)

    result = _derive(
        details,
        primary_place_id=None,
        origin_place_id=None,
        destination_place_id=None,
    )

    assert len(result) == expected_count
    assert all(descriptor.place_id is None for descriptor in result)


def test_non_applicable_places_never_supply_fallbacks() -> None:
    activity = AttractionDetails.model_validate(_attraction_payload())
    activity_plan = _derive(
        activity,
        primary_place_id=None,
        origin_place_id=ORIGIN_PLACE,
        destination_place_id=DESTINATION_PLACE,
    )
    assert activity_plan[0].place_id is None

    same_transport = FlightDetails.model_validate(_flight_payload())
    same_transport_plan = _derive(
        same_transport,
        primary_place_id=PRIMARY_PLACE,
        origin_place_id=None,
        destination_place_id=DESTINATION_PLACE,
    )
    assert same_transport_plan[0].place_id is None

    cross_transport = TrainDetails.model_validate(_train_payload())
    cross_transport_plan = _derive(
        cross_transport,
        primary_place_id=PRIMARY_PLACE,
        origin_place_id=ORIGIN_PLACE,
        destination_place_id=None,
    )
    assert [descriptor.place_id for descriptor in cross_transport_plan] == [
        ORIGIN_PLACE,
        None,
    ]


@pytest.mark.parametrize(
    ("details", "day_mapping"),
    (
        pytest.param(
            AttractionDetails.model_validate(_attraction_payload()),
            {},
            id="single-anchor",
        ),
        pytest.param(
            TrainDetails.model_validate(_train_payload()),
            {DATE_TWO: DAY_TWO},
            id="transport-departure",
        ),
        pytest.param(
            TrainDetails.model_validate(_train_payload()),
            {DATE_ONE: DAY_ONE},
            id="transport-arrival",
        ),
        pytest.param(
            LodgingDetails.model_validate(_lodging_payload()),
            {DATE_TWO: DAY_TWO},
            id="lodging-check-in",
        ),
        pytest.param(
            LodgingDetails.model_validate(_lodging_payload()),
            {DATE_ONE: DAY_ONE},
            id="lodging-check-out",
        ),
    ),
)
def test_every_required_missing_day_is_value_error_without_mapping_mutation(
    details: EventDetails,
    day_mapping: dict[date, UUID],
) -> None:
    before = dict(day_mapping)

    with pytest.raises(ValueError):
        _derive(details, day_mapping)

    assert day_mapping == before


def test_extra_non_anchor_days_are_ignored_without_mapping_mutation() -> None:
    details = AttractionDetails.model_validate(_attraction_payload())
    anchor_only = {DATE_ONE: DAY_ONE}
    with_extra = {
        DATE_ONE: DAY_ONE,
        DATE_TWO: DAY_TWO,
        DATE_THREE: DAY_THREE,
    }
    before = dict(with_extra)

    expected = _derive(details, anchor_only)
    actual = _derive(details, with_extra)

    assert actual == expected
    assert with_extra == before


def test_real_time_mode_integration_produces_all_three_modes() -> None:
    fixed = AttractionDetails.model_validate(_attraction_payload())
    suggested = CheckInSpotDetails.model_validate(_check_in_spot_payload())
    flexible = OtherDetails.model_validate(_other_payload(event_time=None))

    assert _derive(fixed)[0].time_mode is TimeMode.FIXED
    assert _derive(suggested)[0].time_mode is TimeMode.SUGGESTED
    assert _derive(flexible)[0].time_mode is TimeMode.FLEXIBLE


class _FlightSubclass(FlightDetails):
    pass


class _TrainSubclass(TrainDetails):
    pass


class _FerrySubclass(FerryDetails):
    pass


class _LodgingSubclass(LodgingDetails):
    pass


class _AttractionSubclass(AttractionDetails):
    pass


class _CheckInSpotSubclass(CheckInSpotDetails):
    pass


class _ExperienceSubclass(ExperienceDetails):
    pass


class _BreakfastSubclass(BreakfastDetails):
    pass


class _LunchSubclass(LunchDetails):
    pass


class _DinnerSubclass(DinnerDetails):
    pass


class _CafeSubclass(CafeDetails):
    pass


class _OtherDiningSubclass(OtherDiningDetails):
    pass


class _OtherSubclass(OtherDetails):
    pass


SUBCLASS_CASES = (
    pytest.param(_FlightSubclass, _flight_payload(), id="flight"),
    pytest.param(_TrainSubclass, _train_payload(), id="train"),
    pytest.param(_FerrySubclass, _ferry_payload(), id="ferry"),
    pytest.param(_LodgingSubclass, _lodging_payload(), id="lodging"),
    pytest.param(_AttractionSubclass, _attraction_payload(), id="attraction"),
    pytest.param(
        _CheckInSpotSubclass,
        _check_in_spot_payload(),
        id="check-in-spot",
    ),
    pytest.param(_ExperienceSubclass, _experience_payload(), id="experience"),
    pytest.param(_BreakfastSubclass, _breakfast_payload(), id="breakfast"),
    pytest.param(_LunchSubclass, _lunch_payload(), id="lunch"),
    pytest.param(_DinnerSubclass, _dinner_payload(), id="dinner"),
    pytest.param(_CafeSubclass, _cafe_payload(), id="cafe"),
    pytest.param(
        _OtherDiningSubclass,
        _other_dining_payload(),
        id="other-dining",
    ),
    pytest.param(_OtherSubclass, _other_payload(), id="other"),
)


@pytest.mark.parametrize(("subclass", "payload"), SUBCLASS_CASES)
def test_all_thirteen_subclasses_are_rejected(
    subclass: type[BaseModel],
    payload: dict[str, object],
) -> None:
    details = subclass.model_validate(payload)

    with pytest.raises(TypeError):
        _derive(details)


@pytest.mark.parametrize(
    "unsupported",
    (
        pytest.param(_ForeignDetails(kind="flight"), id="foreign-model"),
        pytest.param(_flight_payload(), id="valid-looking-raw-mapping"),
        pytest.param(None, id="none"),
        pytest.param({}, id="empty-mapping"),
        pytest.param(object(), id="object"),
        pytest.param("flight", id="string"),
    ),
)
def test_foreign_raw_and_primitive_inputs_fail_with_type_error(
    unsupported: object,
) -> None:
    with pytest.raises(TypeError):
        _derive(unsupported)


@pytest.mark.parametrize(
    ("name", "model_type", "payload", "expected"),
    BASELINE_CASES,
)
def test_all_thirteen_calls_are_pure_equal_and_fresh(
    name: str,
    model_type: type[BaseModel],
    payload: dict[str, object],
    expected: tuple[tuple[object, ...], ...],
) -> None:
    del name, expected
    details = model_type.model_validate(dict(payload))
    details_before = details.model_dump(mode="json")
    day_mapping = dict(DAY_IDS)
    mapping_before = dict(day_mapping)

    first = _derive(details, day_mapping)
    second = _derive(details, day_mapping)

    assert details.model_dump(mode="json") == details_before
    assert day_mapping == mapping_before
    assert first == second
    assert first is not second
    assert len(first) == len(second)
    assert all(
        first_descriptor is not second_descriptor
        for first_descriptor, second_descriptor in zip(first, second, strict=True)
    )


@pytest.mark.parametrize(
    ("name", "model_type", "payload", "expected"),
    BASELINE_CASES,
)
def test_engine_outputs_are_immutable_and_have_no_planned_end(
    name: str,
    model_type: type[BaseModel],
    payload: dict[str, object],
    expected: tuple[tuple[object, ...], ...],
) -> None:
    del name, expected
    details = model_type.model_validate(dict(payload))

    result = _derive(details)

    assert all(descriptor.planned_end is None for descriptor in result)
    for descriptor in result:
        assert not hasattr(descriptor, "__dict__")
        with pytest.raises(FrozenInstanceError):
            descriptor.planned_end = time(23, 59)
