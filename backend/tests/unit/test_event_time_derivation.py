from __future__ import annotations

import inspect
from collections.abc import Callable
from datetime import time
from typing import get_type_hints

import pytest
from pydantic import BaseModel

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
    LodgingDetails,
    LunchDetails,
    OtherDetails,
    OtherDiningDetails,
    TrainDetails,
    derive_time_mode,
)

PayloadFactory = Callable[[], dict[str, object]]
DetailsModel = type[BaseModel]


def _valid_flight_payload() -> dict[str, object]:
    return {
        "kind": "flight",
        "flight_number": "MU1234",
        "origin_name": "Shanghai Hongqiao",
        "destination_name": "Beijing Capital",
        "departure_date": "2026-01-15",
        "departure_time": "10:00:00",
        "arrival_date": "2026-01-15",
        "arrival_time": "11:00:00",
    }


def _valid_train_payload() -> dict[str, object]:
    return {
        "kind": "train",
        "train_number": "G123",
        "origin_name": "Kunming South",
        "destination_name": "Dali",
        "departure_date": "2026-01-15",
        "departure_time": "10:00:00",
        "arrival_date": "2026-01-15",
        "arrival_time": "11:00:00",
    }


def _valid_ferry_payload() -> dict[str, object]:
    return {
        "kind": "ferry",
        "service_or_route": "Harbour Route 2",
        "origin_name": "Central Pier",
        "destination_name": "Island Pier",
        "departure_date": "2026-01-15",
        "departure_time": "10:00:00",
        "arrival_date": "2026-01-15",
        "arrival_time": "11:00:00",
    }


def _valid_lodging_payload() -> dict[str, object]:
    return {
        "kind": "lodging",
        "name": "Dali Guesthouse",
        "check_in_date": "2026-01-15",
        "check_in_time": "15:00:00",
        "check_out_date": "2026-01-16",
        "check_out_time": "11:00:00",
    }


def _valid_attraction_payload() -> dict[str, object]:
    return {
        "kind": "attraction",
        "name": "Stone Forest",
        "date": "2026-08-01",
    }


def _valid_check_in_spot_payload() -> dict[str, object]:
    return {
        "kind": "check_in_spot",
        "name": "Erhai Viewpoint",
        "date": "2026-08-01",
    }


def _valid_experience_payload() -> dict[str, object]:
    return {
        "kind": "experience",
        "name": "Tea Workshop",
        "date": "2026-08-01",
    }


def _valid_breakfast_payload() -> dict[str, object]:
    return {
        "kind": "breakfast",
        "name": "Rice Noodles",
        "date": "2026-08-01",
    }


def _valid_lunch_payload() -> dict[str, object]:
    return {
        "kind": "lunch",
        "name": "Courtyard Lunch",
        "date": "2026-08-01",
    }


def _valid_dinner_payload() -> dict[str, object]:
    return {
        "kind": "dinner",
        "name": "Lake Dinner",
        "date": "2026-08-01",
    }


def _valid_cafe_payload() -> dict[str, object]:
    return {
        "kind": "cafe",
        "name": "Mountain Cafe",
        "date": "2026-08-01",
    }


def _valid_other_dining_payload() -> dict[str, object]:
    return {
        "kind": "other_dining",
        "name": "Night Market Snack",
        "date": "2026-08-01",
    }


def _valid_other_payload() -> dict[str, object]:
    return {
        "kind": "other",
        "name": "Luggage Storage",
        "date": "2026-08-01",
    }


EXACT_DETAIL_CASES = (
    ("flight", FlightDetails, _valid_flight_payload, TimeMode("fixed")),
    ("train", TrainDetails, _valid_train_payload, TimeMode("fixed")),
    ("ferry", FerryDetails, _valid_ferry_payload, TimeMode("fixed")),
    ("lodging", LodgingDetails, _valid_lodging_payload, TimeMode("fixed")),
    (
        "attraction",
        AttractionDetails,
        _valid_attraction_payload,
        TimeMode("flexible"),
    ),
    (
        "check-in-spot",
        CheckInSpotDetails,
        _valid_check_in_spot_payload,
        TimeMode("flexible"),
    ),
    (
        "experience",
        ExperienceDetails,
        _valid_experience_payload,
        TimeMode("flexible"),
    ),
    (
        "breakfast",
        BreakfastDetails,
        _valid_breakfast_payload,
        TimeMode("flexible"),
    ),
    ("lunch", LunchDetails, _valid_lunch_payload, TimeMode("flexible")),
    ("dinner", DinnerDetails, _valid_dinner_payload, TimeMode("flexible")),
    ("cafe", CafeDetails, _valid_cafe_payload, TimeMode("flexible")),
    (
        "other-dining",
        OtherDiningDetails,
        _valid_other_dining_payload,
        TimeMode("flexible"),
    ),
    ("other", OtherDetails, _valid_other_payload, TimeMode("flexible")),
)

ACTIVITY_CASES = (
    ("attraction", AttractionDetails, _valid_attraction_payload),
    ("check-in-spot", CheckInSpotDetails, _valid_check_in_spot_payload),
    ("experience", ExperienceDetails, _valid_experience_payload),
)

DINING_CASES = (
    ("breakfast", BreakfastDetails, _valid_breakfast_payload),
    ("lunch", LunchDetails, _valid_lunch_payload),
    ("dinner", DinnerDetails, _valid_dinner_payload),
    ("cafe", CafeDetails, _valid_cafe_payload),
    ("other-dining", OtherDiningDetails, _valid_other_dining_payload),
)

TIME_RESERVATION_CASES = (
    (None, None, TimeMode("flexible"), "absent-none"),
    (None, "not_required", TimeMode("flexible"), "absent-not-required"),
    (None, "recommended", TimeMode("flexible"), "absent-recommended"),
    (None, "required", TimeMode("flexible"), "absent-required"),
    (None, "reserved", TimeMode("flexible"), "absent-reserved"),
    (time(0, 0), None, TimeMode("suggested"), "midnight-none"),
    (
        time(0, 0),
        "not_required",
        TimeMode("suggested"),
        "midnight-not-required",
    ),
    (
        time(0, 0),
        "recommended",
        TimeMode("suggested"),
        "midnight-recommended",
    ),
    (
        time(0, 0),
        "required",
        TimeMode("suggested"),
        "midnight-required",
    ),
    (time(0, 0), "reserved", TimeMode("fixed"), "midnight-reserved"),
)


def test_public_callable_has_exact_semantic_signature_and_call_modes() -> None:
    assert callable(derive_time_mode)
    assert derive_time_mode.__name__ == "derive_time_mode"

    signature = inspect.signature(derive_time_mode)
    assert list(signature.parameters) == ["details"]
    parameter = signature.parameters["details"]
    assert parameter.kind is inspect.Parameter.POSITIONAL_OR_KEYWORD
    assert parameter.default is inspect.Parameter.empty

    type_hints = get_type_hints(derive_time_mode, include_extras=True)
    assert type_hints == {"details": EventDetails, "return": TimeMode}

    details = FlightDetails.model_validate(_valid_flight_payload())
    assert derive_time_mode(details) is TimeMode("fixed")
    assert derive_time_mode(details=details) is TimeMode("fixed")


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "expected_mode"),
    EXACT_DETAIL_CASES,
    ids=[case[0] for case in EXACT_DETAIL_CASES],
)
def test_all_thirteen_exact_models_return_test_owned_mode_without_mutation(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_mode: TimeMode,
) -> None:
    del name
    details = model_type.model_validate(payload_factory())
    assert type(details) is model_type
    before = details.model_dump(mode="json")

    first_result = derive_time_mode(details)
    second_result = derive_time_mode(details)

    assert type(first_result) is TimeMode
    assert first_result is expected_mode
    assert second_result is expected_mode
    assert details.model_dump(mode="json") == before


TRANSPORT_VARIANTS = (
    pytest.param(
        FlightDetails,
        {
            **_valid_flight_payload(),
            "origin_timezone": None,
            "destination_timezone": None,
        },
        id="flight-same-day-no-timezones",
    ),
    pytest.param(
        TrainDetails,
        {
            **_valid_train_payload(),
            "departure_time": "23:30:00",
            "arrival_date": "2026-01-16",
            "arrival_time": "01:00:00",
            "origin_timezone": "Asia/Shanghai",
            "destination_timezone": None,
        },
        id="train-cross-day-one-timezone",
    ),
    pytest.param(
        FerryDetails,
        {
            **_valid_ferry_payload(),
            "origin_timezone": "Asia/Shanghai",
            "destination_timezone": "Asia/Shanghai",
        },
        id="ferry-same-day-both-timezones",
    ),
)


@pytest.mark.parametrize(("model_type", "payload"), TRANSPORT_VARIANTS)
def test_transport_date_span_and_timezone_variants_remain_fixed(
    model_type: DetailsModel,
    payload: dict[str, object],
) -> None:
    details = model_type.model_validate(payload)

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is TimeMode("fixed")


@pytest.mark.parametrize(
    "payload",
    (
        pytest.param(
            {
                **_valid_lodging_payload(),
                "check_out_date": "2026-01-15",
                "check_out_time": "16:00:00",
            },
            id="same-day",
        ),
        pytest.param(_valid_lodging_payload(), id="cross-day"),
    ),
)
def test_same_day_and_cross_day_lodging_remain_fixed(
    payload: dict[str, object],
) -> None:
    details = LodgingDetails.model_validate(payload)

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is TimeMode("fixed")


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    ACTIVITY_CASES,
    ids=[case[0] for case in ACTIVITY_CASES],
)
@pytest.mark.parametrize(
    ("arrival_time", "reservation_status", "expected_mode", "case_name"),
    TIME_RESERVATION_CASES,
    ids=[case[3] for case in TIME_RESERVATION_CASES],
)
def test_each_activity_has_complete_time_and_reservation_matrix(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    arrival_time: time | None,
    reservation_status: str | None,
    expected_mode: TimeMode,
    case_name: str,
) -> None:
    del name, case_name
    payload = payload_factory()
    payload.update(
        arrival_time=arrival_time,
        reservation_status=reservation_status,
    )
    details = model_type.model_validate(payload)

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is expected_mode


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    DINING_CASES,
    ids=[case[0] for case in DINING_CASES],
)
@pytest.mark.parametrize(
    ("arrival_time", "reservation_status", "expected_mode", "case_name"),
    TIME_RESERVATION_CASES,
    ids=[case[3] for case in TIME_RESERVATION_CASES],
)
def test_each_dining_kind_has_complete_time_and_reservation_matrix(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    arrival_time: time | None,
    reservation_status: str | None,
    expected_mode: TimeMode,
    case_name: str,
) -> None:
    del name, case_name
    payload = payload_factory()
    payload.update(
        arrival_time=arrival_time,
        reservation_status=reservation_status,
    )
    details = model_type.model_validate(payload)

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is expected_mode


@pytest.mark.parametrize(
    ("event_time", "duration_minutes", "expected_mode"),
    (
        pytest.param(None, None, TimeMode("flexible"), id="absent-no-duration"),
        pytest.param(None, 60, TimeMode("flexible"), id="absent-with-duration"),
        pytest.param(time(0, 0), None, TimeMode("suggested"), id="midnight"),
        pytest.param(
            time(0, 0),
            60,
            TimeMode("suggested"),
            id="midnight-with-duration",
        ),
    ),
)
def test_other_uses_only_time_presence(
    event_time: time | None,
    duration_minutes: int | None,
    expected_mode: TimeMode,
) -> None:
    payload = _valid_other_payload()
    payload.update(time=event_time, duration_minutes=duration_minutes)
    details = OtherDetails.model_validate(payload)

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is expected_mode


def test_reservation_details_do_not_change_activity_mode() -> None:
    payload = _valid_attraction_payload()
    payload.update(arrival_time="10:00:00", reservation_status="recommended")
    without_details = AttractionDetails.model_validate(payload)
    with_details = AttractionDetails.model_validate(
        {**payload, "reservation_details": "Window entry"}
    )

    for details in (without_details, with_details):
        before = details.model_dump(mode="json")

        result = derive_time_mode(details)

        assert type(result) is TimeMode
        assert result is TimeMode("suggested")
        assert details.model_dump(mode="json") == before


def test_reservation_details_do_not_change_dining_mode() -> None:
    payload = _valid_dinner_payload()
    payload.update(arrival_time="19:00:00", reservation_status="required")
    without_details = DinnerDetails.model_validate(payload)
    with_details = DinnerDetails.model_validate(
        {**payload, "reservation_details": "Ask for the terrace"}
    )

    for details in (without_details, with_details):
        before = details.model_dump(mode="json")

        result = derive_time_mode(details)

        assert type(result) is TimeMode
        assert result is TimeMode("suggested")
        assert details.model_dump(mode="json") == before


def test_recommended_dishes_do_not_change_dining_mode() -> None:
    payload = _valid_lunch_payload()
    payload.update(arrival_time="10:00:00", reservation_status="recommended")
    without_dishes = LunchDetails.model_validate(payload)
    with_dishes = LunchDetails.model_validate(
        {**payload, "recommended_dishes": "Noodles and tea"}
    )

    for details in (without_dishes, with_dishes):
        before = details.model_dump(mode="json")

        result = derive_time_mode(details)

        assert type(result) is TimeMode
        assert result is TimeMode("suggested")
        assert details.model_dump(mode="json") == before


def test_activity_duration_does_not_change_mode() -> None:
    payload = _valid_check_in_spot_payload()
    payload.update(arrival_time="10:00:00", reservation_status="required")
    without_duration = CheckInSpotDetails.model_validate(payload)
    with_duration = CheckInSpotDetails.model_validate(
        {**payload, "duration_minutes": 90}
    )

    for details in (without_duration, with_duration):
        before = details.model_dump(mode="json")

        result = derive_time_mode(details)

        assert type(result) is TimeMode
        assert result is TimeMode("suggested")
        assert details.model_dump(mode="json") == before


@pytest.mark.parametrize(
    ("duration_minutes", "reservation_status"),
    (
        pytest.param(None, None, id="no-duration-no-status"),
        pytest.param(60, None, id="duration-no-status"),
        pytest.param(90, "reserved", id="duration-reserved"),
    ),
)
def test_activity_duration_without_time_remains_flexible(
    duration_minutes: int | None,
    reservation_status: str | None,
) -> None:
    payload = _valid_experience_payload()
    payload.update(
        duration_minutes=duration_minutes,
        reservation_status=reservation_status,
    )
    details = ExperienceDetails.model_validate(payload)

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is TimeMode("flexible")


@pytest.mark.parametrize(
    ("model_type", "payload", "expected_mode"),
    (
        pytest.param(
            AttractionDetails,
            {
                **_valid_attraction_payload(),
                "arrival_time": "12:34:56",
                "duration_minutes": 90,
                "reservation_status": "recommended",
                "reservation_details": "Use the east entrance",
            },
            TimeMode("suggested"),
            id="activity",
        ),
        pytest.param(
            DinnerDetails,
            {
                **_valid_dinner_payload(),
                "arrival_time": "19:30:00",
                "reservation_status": "required",
                "reservation_details": "Confirm the terrace table",
                "recommended_dishes": "Fish, vegetables, and tea",
            },
            TimeMode("suggested"),
            id="dining",
        ),
        pytest.param(
            FlightDetails,
            {
                **_valid_flight_payload(),
                "origin_timezone": "Asia/Shanghai",
                "destination_timezone": "Asia/Shanghai",
                "booking_reference": "ABC123",
                "gate": "A12",
            },
            TimeMode("fixed"),
            id="transport",
        ),
        pytest.param(
            OtherDetails,
            {
                **_valid_other_payload(),
                "time": "23:30:00",
                "duration_minutes": 180,
            },
            TimeMode("suggested"),
            id="other",
        ),
    ),
)
def test_populated_optional_fields_are_not_mutated(
    model_type: DetailsModel,
    payload: dict[str, object],
    expected_mode: TimeMode,
) -> None:
    details = model_type.model_validate(payload)
    before = details.model_dump(mode="json")

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is expected_mode
    assert details.model_dump(mode="json") == before


@pytest.mark.parametrize(
    ("model_type", "payload", "expected_mode"),
    (
        pytest.param(
            AttractionDetails,
            {
                **_valid_attraction_payload(),
                "arrival_time": "23:30:00",
                "duration_minutes": 180,
                "reservation_status": "reserved",
            },
            TimeMode("fixed"),
            id="activity-cross-midnight",
        ),
        pytest.param(
            ExperienceDetails,
            {
                **_valid_experience_payload(),
                "arrival_time": "23:30:00",
                "duration_minutes": 10**30,
                "reservation_status": "required",
            },
            TimeMode("suggested"),
            id="activity-extreme-duration",
        ),
        pytest.param(
            OtherDetails,
            {
                **_valid_other_payload(),
                "time": "23:30:00",
                "duration_minutes": 180,
            },
            TimeMode("suggested"),
            id="other-cross-midnight",
        ),
    ),
)
def test_cross_midnight_and_extreme_duration_do_not_derive_an_end(
    model_type: DetailsModel,
    payload: dict[str, object],
    expected_mode: TimeMode,
) -> None:
    details = model_type.model_validate(payload)

    result = derive_time_mode(details)

    assert type(result) is TimeMode
    assert result is expected_mode


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "expected_mode"),
    EXACT_DETAIL_CASES,
    ids=[case[0] for case in EXACT_DETAIL_CASES],
)
def test_subclasses_of_all_thirteen_canonical_models_are_rejected(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_mode: TimeMode,
) -> None:
    del name, expected_mode
    derived_type = type(f"Derived{model_type.__name__}", (model_type,), {})
    derived = derived_type.model_validate(payload_factory())
    assert type(derived) is derived_type

    with pytest.raises(TypeError):
        derive_time_mode(derived)


class ForeignDetails(BaseModel):
    kind: str


def test_foreign_pydantic_model_with_valid_looking_kind_is_rejected() -> None:
    foreign = ForeignDetails(kind="flight")

    with pytest.raises(TypeError):
        derive_time_mode(foreign)


def test_complete_valid_looking_raw_flight_mapping_is_not_parsed() -> None:
    raw_payload = _valid_flight_payload()

    with pytest.raises(TypeError):
        derive_time_mode(raw_payload)


@pytest.mark.parametrize(
    "invalid_details",
    (
        pytest.param(None, id="none"),
        pytest.param({}, id="empty-mapping"),
        pytest.param("flight", id="kind-token"),
        pytest.param(object(), id="plain-object"),
    ),
)
def test_other_non_domain_runtime_objects_raise_type_error(
    invalid_details: object,
) -> None:
    with pytest.raises(TypeError):
        derive_time_mode(invalid_details)
