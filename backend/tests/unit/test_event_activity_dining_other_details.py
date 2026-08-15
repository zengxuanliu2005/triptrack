from __future__ import annotations

import inspect
import json
import types
import typing
from collections import UserString
from collections.abc import Callable, Mapping
from datetime import UTC, date, datetime, time
from decimal import Decimal

import pytest
from pydantic import BaseModel, TypeAdapter, ValidationError

import app.models.events as events_module
from app.models.core import ApiModel
from app.models.events import (
    AttractionDetails,
    BreakfastDetails,
    CafeDetails,
    CheckInSpotDetails,
    CommonEventCreate,
    CommonEventPersisted,
    CommonEventUpdate,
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
)

PayloadFactory = Callable[[], dict[str, object]]
DetailsModel = type[ApiModel]

EXPECTED_PUBLIC_PYDANTIC_MODEL_NAMES = frozenset(
    {
        "CommonEventCreate",
        "CommonEventUpdate",
        "CommonEventPersisted",
        "FlightDetails",
        "TrainDetails",
        "FerryDetails",
        "LodgingDetails",
        "AttractionDetails",
        "CheckInSpotDetails",
        "ExperienceDetails",
        "BreakfastDetails",
        "LunchDetails",
        "DinnerDetails",
        "CafeDetails",
        "OtherDiningDetails",
        "OtherDetails",
    }
)

EXPECTED_EVENT_KIND_TOKENS = (
    "flight",
    "train",
    "ferry",
    "lodging",
    "attraction",
    "check_in_spot",
    "experience",
    "breakfast",
    "lunch",
    "dinner",
    "cafe",
    "other_dining",
    "other",
)
EXPECTED_05C_KIND_TOKENS = (
    "attraction",
    "check_in_spot",
    "experience",
    "breakfast",
    "lunch",
    "dinner",
    "cafe",
    "other_dining",
    "other",
)
EXPECTED_RESERVATION_STATUS_TOKENS = (
    "not_required",
    "recommended",
    "required",
    "reserved",
)

ATTRACTION_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
ATTRACTION_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "duration_minutes",
        "reservation_status",
        "reservation_details",
    }
)
CHECK_IN_SPOT_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
CHECK_IN_SPOT_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "duration_minutes",
        "reservation_status",
        "reservation_details",
    }
)
EXPERIENCE_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
EXPERIENCE_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "duration_minutes",
        "reservation_status",
        "reservation_details",
    }
)
BREAKFAST_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
BREAKFAST_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "reservation_status",
        "reservation_details",
        "recommended_dishes",
    }
)
LUNCH_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
LUNCH_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "reservation_status",
        "reservation_details",
        "recommended_dishes",
    }
)
DINNER_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
DINNER_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "reservation_status",
        "reservation_details",
        "recommended_dishes",
    }
)
CAFE_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
CAFE_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "reservation_status",
        "reservation_details",
        "recommended_dishes",
    }
)
OTHER_DINING_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
OTHER_DINING_OPTIONAL_FIELDS = frozenset(
    {
        "arrival_time",
        "reservation_status",
        "reservation_details",
        "recommended_dishes",
    }
)
OTHER_REQUIRED_FIELDS = frozenset({"kind", "name", "date"})
OTHER_OPTIONAL_FIELDS = frozenset({"time", "duration_minutes"})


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
    return {"kind": "attraction", "name": "Stone Forest", "date": "2026-08-01"}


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
    return {"kind": "breakfast", "name": "Rice Noodles", "date": "2026-08-01"}


def _valid_lunch_payload() -> dict[str, object]:
    return {"kind": "lunch", "name": "Courtyard Lunch", "date": "2026-08-01"}


def _valid_dinner_payload() -> dict[str, object]:
    return {"kind": "dinner", "name": "Lake Dinner", "date": "2026-08-01"}


def _valid_cafe_payload() -> dict[str, object]:
    return {"kind": "cafe", "name": "Mountain Cafe", "date": "2026-08-01"}


def _valid_other_dining_payload() -> dict[str, object]:
    return {
        "kind": "other_dining",
        "name": "Night Market Snack",
        "date": "2026-08-01",
    }


def _valid_other_payload() -> dict[str, object]:
    return {"kind": "other", "name": "Luggage Storage", "date": "2026-08-01"}


def _full_activity_payload(factory: PayloadFactory) -> dict[str, object]:
    payload = factory()
    payload.update(
        arrival_time="23:30:00",
        duration_minutes=180,
        reservation_status="not_required",
        reservation_details=" Walk-in only. ",
    )
    return payload


def _full_dining_payload(factory: PayloadFactory) -> dict[str, object]:
    payload = factory()
    payload.update(
        arrival_time="19:15:00",
        reservation_status="reserved",
        reservation_details=" Window table. ",
        recommended_dishes=" Fish, vegetables, tea. ",
    )
    return payload


def _full_attraction_payload() -> dict[str, object]:
    return _full_activity_payload(_valid_attraction_payload)


def _full_check_in_spot_payload() -> dict[str, object]:
    return _full_activity_payload(_valid_check_in_spot_payload)


def _full_experience_payload() -> dict[str, object]:
    return _full_activity_payload(_valid_experience_payload)


def _full_breakfast_payload() -> dict[str, object]:
    return _full_dining_payload(_valid_breakfast_payload)


def _full_lunch_payload() -> dict[str, object]:
    return _full_dining_payload(_valid_lunch_payload)


def _full_dinner_payload() -> dict[str, object]:
    return _full_dining_payload(_valid_dinner_payload)


def _full_cafe_payload() -> dict[str, object]:
    return _full_dining_payload(_valid_cafe_payload)


def _full_other_dining_payload() -> dict[str, object]:
    return _full_dining_payload(_valid_other_dining_payload)


def _full_other_payload() -> dict[str, object]:
    payload = _valid_other_payload()
    payload.update(time="23:30:00", duration_minutes=180)
    return payload


DETAIL_CASES = (
    (
        "attraction",
        AttractionDetails,
        _valid_attraction_payload,
        _full_attraction_payload,
        ATTRACTION_REQUIRED_FIELDS,
        ATTRACTION_OPTIONAL_FIELDS,
    ),
    (
        "check-in-spot",
        CheckInSpotDetails,
        _valid_check_in_spot_payload,
        _full_check_in_spot_payload,
        CHECK_IN_SPOT_REQUIRED_FIELDS,
        CHECK_IN_SPOT_OPTIONAL_FIELDS,
    ),
    (
        "experience",
        ExperienceDetails,
        _valid_experience_payload,
        _full_experience_payload,
        EXPERIENCE_REQUIRED_FIELDS,
        EXPERIENCE_OPTIONAL_FIELDS,
    ),
    (
        "breakfast",
        BreakfastDetails,
        _valid_breakfast_payload,
        _full_breakfast_payload,
        BREAKFAST_REQUIRED_FIELDS,
        BREAKFAST_OPTIONAL_FIELDS,
    ),
    (
        "lunch",
        LunchDetails,
        _valid_lunch_payload,
        _full_lunch_payload,
        LUNCH_REQUIRED_FIELDS,
        LUNCH_OPTIONAL_FIELDS,
    ),
    (
        "dinner",
        DinnerDetails,
        _valid_dinner_payload,
        _full_dinner_payload,
        DINNER_REQUIRED_FIELDS,
        DINNER_OPTIONAL_FIELDS,
    ),
    (
        "cafe",
        CafeDetails,
        _valid_cafe_payload,
        _full_cafe_payload,
        CAFE_REQUIRED_FIELDS,
        CAFE_OPTIONAL_FIELDS,
    ),
    (
        "other-dining",
        OtherDiningDetails,
        _valid_other_dining_payload,
        _full_other_dining_payload,
        OTHER_DINING_REQUIRED_FIELDS,
        OTHER_DINING_OPTIONAL_FIELDS,
    ),
    (
        "other",
        OtherDetails,
        _valid_other_payload,
        _full_other_payload,
        OTHER_REQUIRED_FIELDS,
        OTHER_OPTIONAL_FIELDS,
    ),
)

KIND_CASES = (
    ("attraction", AttractionDetails, _valid_attraction_payload, "attraction"),
    (
        "check-in-spot",
        CheckInSpotDetails,
        _valid_check_in_spot_payload,
        "check_in_spot",
    ),
    ("experience", ExperienceDetails, _valid_experience_payload, "experience"),
    ("breakfast", BreakfastDetails, _valid_breakfast_payload, "breakfast"),
    ("lunch", LunchDetails, _valid_lunch_payload, "lunch"),
    ("dinner", DinnerDetails, _valid_dinner_payload, "dinner"),
    ("cafe", CafeDetails, _valid_cafe_payload, "cafe"),
    (
        "other-dining",
        OtherDiningDetails,
        _valid_other_dining_payload,
        "other_dining",
    ),
    ("other", OtherDetails, _valid_other_payload, "other"),
)

NAME_CASES = tuple(
    (name, model_type, payload_factory)
    for name, model_type, payload_factory, _, _, _ in DETAIL_CASES
)

DURATION_CASES = (
    ("attraction", AttractionDetails, _valid_attraction_payload),
    ("check-in-spot", CheckInSpotDetails, _valid_check_in_spot_payload),
    ("experience", ExperienceDetails, _valid_experience_payload),
    ("other", OtherDetails, _valid_other_payload),
)

RESERVATION_CASES = (
    ("activity", AttractionDetails, _valid_attraction_payload),
    ("dining", DinnerDetails, _valid_dinner_payload),
)

LONG_STRING_CASES = (
    (
        "reservation-details",
        AttractionDetails,
        _valid_attraction_payload,
        "reservation_details",
        {"reservation_status": "reserved"},
    ),
    (
        "dining-reservation-details",
        DinnerDetails,
        _valid_dinner_payload,
        "reservation_details",
        {"reservation_status": "reserved"},
    ),
    (
        "recommended-dishes",
        DinnerDetails,
        _valid_dinner_payload,
        "recommended_dishes",
        {},
    ),
)

EVENT_DETAILS_CASES = (
    ("flight", FlightDetails, _valid_flight_payload),
    ("train", TrainDetails, _valid_train_payload),
    ("ferry", FerryDetails, _valid_ferry_payload),
    ("lodging", LodgingDetails, _valid_lodging_payload),
    ("attraction", AttractionDetails, _valid_attraction_payload),
    ("check_in_spot", CheckInSpotDetails, _valid_check_in_spot_payload),
    ("experience", ExperienceDetails, _valid_experience_payload),
    ("breakfast", BreakfastDetails, _valid_breakfast_payload),
    ("lunch", LunchDetails, _valid_lunch_payload),
    ("dinner", DinnerDetails, _valid_dinner_payload),
    ("cafe", CafeDetails, _valid_cafe_payload),
    ("other_dining", OtherDiningDetails, _valid_other_dining_payload),
    ("other", OtherDetails, _valid_other_payload),
)

EXPECTED_EVENT_DETAILS_MODEL_TYPES = frozenset(
    {
        FlightDetails,
        TrainDetails,
        FerryDetails,
        LodgingDetails,
        AttractionDetails,
        CheckInSpotDetails,
        ExperienceDetails,
        BreakfastDetails,
        LunchDetails,
        DinnerDetails,
        CafeDetails,
        OtherDiningDetails,
        OtherDetails,
    }
)
EXPECTED_EVENT_DETAILS_CLASS_NAMES = {
    "flight": "FlightDetails",
    "train": "TrainDetails",
    "ferry": "FerryDetails",
    "lodging": "LodgingDetails",
    "attraction": "AttractionDetails",
    "check_in_spot": "CheckInSpotDetails",
    "experience": "ExperienceDetails",
    "breakfast": "BreakfastDetails",
    "lunch": "LunchDetails",
    "dinner": "DinnerDetails",
    "cafe": "CafeDetails",
    "other_dining": "OtherDiningDetails",
    "other": "OtherDetails",
}

EVENT_DETAILS_ADAPTER = TypeAdapter(EventDetails)


def _assert_error(
    exc_info: pytest.ExceptionInfo[ValidationError],
    location: tuple[object, ...],
    *,
    error_type: str | None = None,
    message_fragment: str | None = None,
    only_error: bool = False,
) -> None:
    errors = exc_info.value.errors(include_url=False)
    matches = [error for error in errors if tuple(error["loc"]) == location]
    assert matches, errors
    if error_type is not None:
        assert any(error["type"] == error_type for error in matches), errors
    if message_fragment is not None:
        assert any(message_fragment in str(error["msg"]) for error in matches), errors
    if only_error:
        assert len(errors) == 1, errors


def _schema_types(field_schema: object, root_schema: dict[str, object]) -> set[str]:
    types_found: set[str] = set()

    def collect(schema: object) -> None:
        if not isinstance(schema, dict):
            return
        reference = schema.get("$ref")
        if isinstance(reference, str) and reference.startswith("#/"):
            target: object = root_schema
            for component in reference[2:].split("/"):
                assert isinstance(target, dict)
                target = target[component.replace("~1", "/").replace("~0", "~")]
            collect(target)
        schema_type = schema.get("type")
        if isinstance(schema_type, str):
            types_found.add(schema_type)
        elif isinstance(schema_type, list):
            types_found.update(
                item for item in schema_type if isinstance(item, str)
            )
        for branch_name in ("anyOf", "oneOf", "allOf"):
            branches = schema.get(branch_name)
            if isinstance(branches, list):
                for branch in branches:
                    collect(branch)

    collect(field_schema)
    return types_found


def _schema_has_constraint(field_schema: object, key: str, value: object) -> bool:
    if not isinstance(field_schema, dict):
        return False
    if field_schema.get(key) == value:
        return True
    return any(
        _schema_has_constraint(child, key, value)
        for branch_name in ("anyOf", "oneOf", "allOf")
        for child in (
            field_schema.get(branch_name)
            if isinstance(field_schema.get(branch_name), list)
            else []
        )
    )


@pytest.mark.parametrize(
    (
        "name",
        "model_type",
        "payload_factory",
        "full_payload_factory",
        "required_fields",
        "optional_fields",
    ),
    DETAIL_CASES,
    ids=[case[0] for case in DETAIL_CASES],
)
def test_each_05c_model_has_its_exact_test_owned_field_matrix(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    full_payload_factory: PayloadFactory,
    required_fields: frozenset[str],
    optional_fields: frozenset[str],
) -> None:
    del name, payload_factory, full_payload_factory

    assert set(model_type.model_fields) == required_fields | optional_fields
    assert {
        field_name
        for field_name, field_info in model_type.model_fields.items()
        if field_info.is_required()
    } == required_fields


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name"),
    tuple(
        (model_type, payload_factory, field_name)
        for _, model_type, payload_factory, _, required_fields, _ in DETAIL_CASES
        for field_name in sorted(required_fields)
    ),
)
def test_every_required_field_rejects_omission(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
) -> None:
    payload = payload_factory()
    del payload[field_name]

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (field_name,), error_type="missing", only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name"),
    tuple(
        (model_type, payload_factory, field_name)
        for _, model_type, payload_factory, _, required_fields, _ in DETAIL_CASES
        for field_name in sorted(required_fields)
    ),
)
def test_every_required_field_rejects_explicit_null(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
) -> None:
    payload = payload_factory()
    payload[field_name] = None

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (field_name,), only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "required_fields", "optional_field"),
    tuple(
        (model_type, payload_factory, required_fields, field_name)
        for _, model_type, payload_factory, _, required_fields, optional_fields in (
            DETAIL_CASES
        )
        for field_name in sorted(optional_fields)
    ),
)
def test_every_optional_field_collapses_omitted_and_null_to_canonical_null(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    required_fields: frozenset[str],
    optional_field: str,
) -> None:
    omitted_model = model_type.model_validate(payload_factory())
    explicit_payload = payload_factory()
    explicit_payload[optional_field] = None
    explicit_model = model_type.model_validate(explicit_payload)

    omitted_dump = omitted_model.model_dump(mode="json")
    explicit_dump = explicit_model.model_dump(mode="json")

    assert getattr(omitted_model, optional_field) is None
    assert getattr(explicit_model, optional_field) is None
    assert omitted_dump == explicit_dump
    assert optional_field in omitted_dump
    assert omitted_dump[optional_field] is None
    assert required_fields <= omitted_dump.keys()
    assert set(omitted_dump) == set(model_type.model_fields)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "expected_kind"),
    tuple((case[1], case[2], case[3]) for case in KIND_CASES),
)
def test_each_kind_accepts_only_its_exact_required_token(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_kind: str,
) -> None:
    model = model_type.model_validate(payload_factory())
    schema = model_type.model_json_schema(mode="validation")

    assert model.kind == expected_kind
    assert model_type.model_fields["kind"].is_required()
    assert "kind" in schema["required"]
    assert schema["properties"]["kind"] == {
        "const": expected_kind,
        "title": "Kind",
        "type": "string",
    }


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "expected_kind", "invalid_kind"),
    tuple(
        (model_type, payload_factory, expected_kind, invalid_kind)
        for _, model_type, payload_factory, expected_kind in KIND_CASES
        for invalid_kind in EXPECTED_EVENT_KIND_TOKENS
        if invalid_kind != expected_kind
    ),
)
def test_every_model_rejects_every_other_exact_event_kind(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_kind: str,
    invalid_kind: str,
) -> None:
    assert invalid_kind != expected_kind
    payload = payload_factory()
    payload["kind"] = invalid_kind

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("kind",), error_type="literal_error", only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "expected_kind", "invalid_kind"),
    tuple(
        (model_type, payload_factory, expected_kind, invalid_kind)
        for _, model_type, payload_factory, expected_kind in KIND_CASES
        for invalid_kind in (
            expected_kind.upper(),
            expected_kind.title(),
            f" {expected_kind}",
            f"{expected_kind} ",
            "unknown",
        )
    ),
)
def test_each_kind_rejects_case_whitespace_and_unknown_variants(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_kind: str,
    invalid_kind: str,
) -> None:
    assert invalid_kind != expected_kind
    payload = payload_factory()
    payload["kind"] = invalid_kind

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("kind",), error_type="literal_error", only_error=True)


INVALID_KIND_PRIMITIVES = (
    pytest.param(1, id="int"),
    pytest.param(1.0, id="float"),
    pytest.param(True, id="true"),
    pytest.param(False, id="false"),
    pytest.param(b"attraction", id="bytes"),
    pytest.param(bytearray(b"attraction"), id="bytearray"),
    pytest.param(["attraction"], id="list"),
    pytest.param({"kind": "attraction"}, id="dict"),
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in KIND_CASES),
)
@pytest.mark.parametrize("invalid_kind", INVALID_KIND_PRIMITIVES)
def test_each_kind_rejects_wrong_primitives_without_coercion(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    invalid_kind: object,
) -> None:
    payload = payload_factory()
    payload["kind"] = invalid_kind

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("kind",), error_type="literal_error", only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "expected_kind"),
    tuple((case[1], case[2], case[3]) for case in KIND_CASES),
)
def test_each_05c_kind_rejects_equality_compatible_non_string(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_kind: str,
) -> None:
    disguised_kind = UserString(expected_kind)
    assert disguised_kind == expected_kind
    assert not isinstance(disguised_kind, str)
    payload = payload_factory()
    payload["kind"] = disguised_kind

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        error_type="value_error",
        message_fragment="value must be a string",
        only_error=True,
    )


INVALID_BUSINESS_STRING_VALUES = (
    pytest.param(123, id="int"),
    pytest.param(12.5, id="float"),
    pytest.param(True, id="bool"),
    pytest.param(b"ABC", id="bytes"),
    pytest.param(bytearray(b"ABC"), id="bytearray"),
    pytest.param(["ABC"], id="list"),
    pytest.param({"value": "ABC"}, id="dict"),
    pytest.param(object(), id="object"),
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in NAME_CASES),
)
@pytest.mark.parametrize("invalid_value", INVALID_BUSINESS_STRING_VALUES)
def test_every_name_rejects_non_string_coercion(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    invalid_value: object,
) -> None:
    payload = payload_factory()
    payload["name"] = invalid_value

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("name",), only_error=True)


UNICODE_BLANK_VALUES = (
    "",
    " ",
    "\t",
    "\n",
    " \t\n ",
    "\u3000",
    "\u3000\u3000",
    " \t\u3000\n",
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in NAME_CASES),
)
@pytest.mark.parametrize("blank_value", UNICODE_BLANK_VALUES)
def test_every_name_rejects_unicode_whitespace_only(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    blank_value: str,
) -> None:
    payload = payload_factory()
    payload["name"] = blank_value

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        ("name",),
        message_fragment="non-whitespace character",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in NAME_CASES),
)
@pytest.mark.parametrize(
    "preserved_value",
    ("ABC", " ABC ", "A B", "\u3000A\u3000"),
)
def test_every_name_preserves_original_nonblank_text(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    preserved_value: str,
) -> None:
    payload = payload_factory()
    payload["name"] = preserved_value

    model = model_type.model_validate(payload)

    assert model.name == preserved_value
    assert model.model_dump(mode="json")["name"] == preserved_value


SHORT_STRING_BOUNDARIES = (
    pytest.param("A" * 256, True, id="ascii-256"),
    pytest.param("A" * 257, False, id="ascii-257"),
    pytest.param("你" * 256, True, id="multibyte-256"),
    pytest.param("你" * 257, False, id="multibyte-257"),
    pytest.param("e\u0301" * 128, True, id="combining-256"),
    pytest.param(("e\u0301" * 128) + "x", False, id="combining-257"),
    pytest.param(" " + ("A" * 255), True, id="original-256-with-space"),
    pytest.param(" " + ("A" * 256), False, id="original-257-with-space"),
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in NAME_CASES),
)
@pytest.mark.parametrize(("value", "accepted"), SHORT_STRING_BOUNDARIES)
def test_every_name_counts_original_unicode_code_points_to_256(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    value: str,
    accepted: bool,
) -> None:
    assert len(value) == (256 if accepted else 257)
    payload = payload_factory()
    payload["name"] = value

    if accepted:
        model = model_type.model_validate(payload)
        assert model.name == value
        return

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)
    _assert_error(exc_info, ("name",), error_type="too_long", only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name", "dependencies"),
    tuple((case[1], case[2], case[3], case[4]) for case in LONG_STRING_CASES),
)
@pytest.mark.parametrize("invalid_value", INVALID_BUSINESS_STRING_VALUES)
def test_each_long_text_field_rejects_non_string_coercion(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    dependencies: dict[str, object],
    invalid_value: object,
) -> None:
    payload = payload_factory()
    payload.update(dependencies)
    payload[field_name] = invalid_value

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (field_name,), only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name", "dependencies"),
    tuple((case[1], case[2], case[3], case[4]) for case in LONG_STRING_CASES),
)
@pytest.mark.parametrize("blank_value", UNICODE_BLANK_VALUES)
def test_each_long_text_field_rejects_unicode_whitespace_only(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    dependencies: dict[str, object],
    blank_value: str,
) -> None:
    payload = payload_factory()
    payload.update(dependencies)
    payload[field_name] = blank_value

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (field_name,),
        message_fragment="non-whitespace character",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name", "dependencies"),
    tuple((case[1], case[2], case[3], case[4]) for case in LONG_STRING_CASES),
)
@pytest.mark.parametrize(
    "preserved_value",
    ("Free-form text", " Free-form text ", "A B", "\u3000A\u3000"),
)
def test_each_long_text_field_preserves_single_free_form_string(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    dependencies: dict[str, object],
    preserved_value: str,
) -> None:
    payload = payload_factory()
    payload.update(dependencies)
    payload[field_name] = preserved_value

    model = model_type.model_validate(payload)

    assert getattr(model, field_name) == preserved_value
    assert isinstance(getattr(model, field_name), str)
    assert model.model_dump(mode="json")[field_name] == preserved_value


LONG_STRING_BOUNDARIES = (
    pytest.param("A" * 2000, True, id="ascii-2000"),
    pytest.param("A" * 2001, False, id="ascii-2001"),
    pytest.param("你" * 2000, True, id="multibyte-2000"),
    pytest.param("你" * 2001, False, id="multibyte-2001"),
    pytest.param("e\u0301" * 1000, True, id="combining-2000"),
    pytest.param(("e\u0301" * 1000) + "x", False, id="combining-2001"),
    pytest.param(" " + ("A" * 1999), True, id="original-2000-with-space"),
    pytest.param(" " + ("A" * 2000), False, id="original-2001-with-space"),
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name", "dependencies"),
    tuple((case[1], case[2], case[3], case[4]) for case in LONG_STRING_CASES),
)
@pytest.mark.parametrize(("value", "accepted"), LONG_STRING_BOUNDARIES)
def test_each_long_text_field_counts_original_unicode_code_points_to_2000(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    dependencies: dict[str, object],
    value: str,
    accepted: bool,
) -> None:
    assert len(value) == (2000 if accepted else 2001)
    payload = payload_factory()
    payload.update(dependencies)
    payload[field_name] = value

    if accepted:
        model = model_type.model_validate(payload)
        assert getattr(model, field_name) == value
        return

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)
    _assert_error(exc_info, (field_name,), error_type="too_long", only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in DURATION_CASES),
)
@pytest.mark.parametrize("valid_duration", (1, 30, 10**30))
def test_activity_and_other_duration_accept_strict_positive_unbounded_integers(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    valid_duration: int,
) -> None:
    payload = payload_factory()
    payload["duration_minutes"] = valid_duration

    model = model_type.model_validate(payload)

    assert model.duration_minutes == valid_duration


INVALID_DURATIONS = (
    pytest.param(0, id="zero"),
    pytest.param(-1, id="negative"),
    pytest.param(True, id="true"),
    pytest.param(False, id="false"),
    pytest.param(1.0, id="float-one"),
    pytest.param(30.0, id="float-thirty"),
    pytest.param("30", id="numeric-string"),
    pytest.param(Decimal("30"), id="decimal"),
    pytest.param(b"30", id="bytes"),
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in DURATION_CASES),
)
@pytest.mark.parametrize("invalid_duration", INVALID_DURATIONS)
def test_activity_and_other_duration_reject_coercion_and_nonpositive_values(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    invalid_duration: object,
) -> None:
    payload = payload_factory()
    payload["duration_minutes"] = invalid_duration

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("duration_minutes",), only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in DURATION_CASES),
)
def test_duration_accepts_a_json_integer_without_coercion(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
) -> None:
    payload = payload_factory()
    payload["duration_minutes"] = 30

    model = model_type.model_validate_json(json.dumps(payload))

    assert model.duration_minutes == 30


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in RESERVATION_CASES),
)
@pytest.mark.parametrize("status", EXPECTED_RESERVATION_STATUS_TOKENS)
def test_activity_and_dining_accept_each_exact_reservation_status(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    status: str,
) -> None:
    payload = payload_factory()
    payload["reservation_status"] = status

    model = model_type.model_validate(payload)

    assert model.reservation_status == status
    assert model.model_dump(mode="json")["reservation_status"] == status


INVALID_RESERVATION_STATUSES = (
    pytest.param("Reserved", id="case"),
    pytest.param("RESERVED", id="uppercase"),
    pytest.param(" reserved", id="leading-space"),
    pytest.param("reserved ", id="trailing-space"),
    pytest.param("booked", id="unknown"),
    pytest.param(1, id="int"),
    pytest.param(1.0, id="float"),
    pytest.param(True, id="bool"),
    pytest.param(b"reserved", id="bytes"),
    pytest.param(bytearray(b"reserved"), id="bytearray"),
    pytest.param(["reserved"], id="list"),
    pytest.param({"status": "reserved"}, id="dict"),
    pytest.param(object(), id="object"),
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in RESERVATION_CASES),
)
@pytest.mark.parametrize("invalid_status", INVALID_RESERVATION_STATUSES)
def test_activity_and_dining_reject_nonexact_reservation_status(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    invalid_status: object,
) -> None:
    payload = payload_factory()
    payload["reservation_status"] = invalid_status

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("reservation_status",), only_error=True)


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in RESERVATION_CASES),
)
@pytest.mark.parametrize("status", EXPECTED_RESERVATION_STATUS_TOKENS)
def test_activity_and_dining_reject_equality_compatible_non_string_status(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    status: str,
) -> None:
    disguised_status = UserString(status)
    assert disguised_status == status
    assert not isinstance(disguised_status, str)
    payload = payload_factory()
    payload["reservation_status"] = disguised_status

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        ("reservation_status",),
        error_type="value_error",
        message_fragment="value must be a string",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in RESERVATION_CASES),
)
@pytest.mark.parametrize("status_value", (pytest.param("omitted"), pytest.param(None)))
def test_reservation_details_require_nonnull_status_on_both_shared_paths(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    status_value: str | None,
) -> None:
    payload = payload_factory()
    payload["reservation_details"] = "Walk-in only"
    if status_value is None:
        payload["reservation_status"] = None

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="reservation_status is required",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in RESERVATION_CASES),
)
@pytest.mark.parametrize("status", EXPECTED_RESERVATION_STATUS_TOKENS)
def test_each_status_allows_nonnull_reservation_details(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    status: str,
) -> None:
    payload = payload_factory()
    payload.update(
        reservation_status=status,
        reservation_details="Walk-in only",
    )

    model = model_type.model_validate(payload)

    assert model.reservation_status == status
    assert model.reservation_details == "Walk-in only"


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in RESERVATION_CASES),
)
@pytest.mark.parametrize("status", EXPECTED_RESERVATION_STATUS_TOKENS)
@pytest.mark.parametrize("details_value", (pytest.param("omitted"), pytest.param(None)))
def test_each_status_allows_omitted_or_null_reservation_details(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    status: str,
    details_value: str | None,
) -> None:
    payload = payload_factory()
    payload["reservation_status"] = status
    if details_value is None:
        payload["reservation_details"] = None

    model = model_type.model_validate(payload)

    assert model.reservation_details is None


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "extra_field", "value"),
    (
        (
            AttractionDetails,
            _valid_attraction_payload,
            "recommended_dishes",
            "Fish",
        ),
        (DinnerDetails, _valid_dinner_payload, "duration_minutes", 60),
        (OtherDetails, _valid_other_payload, "reservation_status", "reserved"),
        (OtherDetails, _valid_other_payload, "recommended_dishes", "Fish"),
        (DinnerDetails, _valid_dinner_payload, "time", "19:00:00"),
        (AttractionDetails, _valid_attraction_payload, "time", "09:00:00"),
        (DinnerDetails, _valid_dinner_payload, "meal_type", "dinner"),
    ),
)
def test_cross_group_fields_fail_as_isolated_forbidden_extras(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    extra_field: str,
    value: object,
) -> None:
    payload = payload_factory()
    payload[extra_field] = value

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (extra_field,),
        error_type="extra_forbidden",
        only_error=True,
    )


COMMON_AND_SERVICE_EXTRAS = (
    ("id", "550e8400-e29b-41d4-a716-446655440000"),
    ("trip_id", "6ba7b810-9dad-41d1-80b4-00c04fd430c8"),
    ("category", "activity"),
    ("subtype", "attraction"),
    ("title", "Client title"),
    ("notes", "Event notes"),
    ("price_amount", "12.50"),
    ("currency", "CNY"),
    ("primary_place_id", "123e4567-e89b-42d3-a456-426614174000"),
    ("origin_place_id", "123e4567-e89b-42d3-a456-426614174001"),
    ("destination_place_id", "123e4567-e89b-42d3-a456-426614174002"),
    ("details_schema_version", 1),
    ("schema_version", 1),
    ("version", 1),
    ("create_fingerprint", "a" * 64),
    ("create_fingerprint_version", 1),
    ("created_at", "2026-08-01T00:00:00.000Z"),
    ("updated_at", "2026-08-01T00:00:00.000Z"),
    ("time_mode", "fixed"),
    ("order_version", 1),
    ("position", 0),
)


@pytest.mark.parametrize(("extra_field", "value"), COMMON_AND_SERVICE_EXTRAS)
def test_common_service_place_version_and_projection_truth_stay_outside_details(
    extra_field: str,
    value: object,
) -> None:
    payload = _valid_attraction_payload()
    payload[extra_field] = value

    with pytest.raises(ValidationError) as exc_info:
        AttractionDetails.model_validate(payload)

    _assert_error(
        exc_info,
        (extra_field,),
        error_type="extra_forbidden",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in DETAIL_CASES),
)
def test_every_05c_model_reuses_local_date_and_canonical_serialization(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
) -> None:
    payload = payload_factory()
    payload["date"] = date(2026, 8, 1)

    model = model_type.model_validate(payload)

    assert model.date == date(2026, 8, 1)
    assert model.model_dump(mode="json")["date"] == "2026-08-01"


@pytest.mark.parametrize(
    ("model_type", "payload_factory"),
    tuple((case[1], case[2]) for case in DETAIL_CASES),
)
@pytest.mark.parametrize(
    "invalid_date",
    (
        datetime(2026, 8, 1, 0, 0),
        "2026-8-01",
        "2026-02-30",
        20260801,
    ),
)
def test_05c_date_fields_do_not_bypass_local_date_validation(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    invalid_date: object,
) -> None:
    payload = payload_factory()
    payload["date"] = invalid_date

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("date",), only_error=True)


LOCAL_TIME_CASES = (
    (AttractionDetails, _valid_attraction_payload, "arrival_time"),
    (DinnerDetails, _valid_dinner_payload, "arrival_time"),
    (OtherDetails, _valid_other_payload, "time"),
)


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name"),
    LOCAL_TIME_CASES,
)
def test_05c_time_fields_reuse_exact_second_local_time(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
) -> None:
    payload = payload_factory()
    payload[field_name] = time(8, 30, 5)

    model = model_type.model_validate(payload)

    assert getattr(model, field_name) == time(8, 30, 5)
    assert model.model_dump(mode="json")[field_name] == "08:30:05"


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "field_name"),
    LOCAL_TIME_CASES,
)
@pytest.mark.parametrize(
    "invalid_time",
    (
        "08:30",
        "8:30:00",
        "08:30:00.1",
        "08:30:00+08:00",
        time(8, 30, tzinfo=UTC),
        datetime(2026, 8, 1, 8, 30),
        83000,
    ),
)
def test_05c_time_fields_do_not_bypass_local_time_validation(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    invalid_time: object,
) -> None:
    payload = payload_factory()
    payload[field_name] = invalid_time

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (field_name,), only_error=True)


@pytest.mark.parametrize(
    "timezone_field",
    (
        "timezone",
        "origin_timezone",
        "destination_timezone",
        "iana_timezone",
        "utc_offset",
        "fold",
    ),
)
def test_timezone_offset_and_dst_fields_are_forbidden(timezone_field: str) -> None:
    payload = _valid_attraction_payload()
    payload[timezone_field] = "Asia/Shanghai"

    with pytest.raises(ValidationError) as exc_info:
        AttractionDetails.model_validate(payload)

    _assert_error(
        exc_info,
        (timezone_field,),
        error_type="extra_forbidden",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("model_type", "payload", "time_field"),
    (
        (
            AttractionDetails,
            {
                "kind": "attraction",
                "name": "Late activity",
                "date": "2026-08-01",
                "arrival_time": "23:30:00",
                "duration_minutes": 600,
            },
            "arrival_time",
        ),
        (
            OtherDetails,
            {
                "kind": "other",
                "name": "Late task",
                "date": "2026-08-01",
                "time": "23:30:00",
                "duration_minutes": 600,
            },
            "time",
        ),
    ),
)
def test_late_time_and_long_duration_are_stored_without_derived_chronology(
    model_type: DetailsModel,
    payload: dict[str, object],
    time_field: str,
) -> None:
    model = model_type.model_validate(payload)
    canonical = model.model_dump(mode="json")

    assert canonical["date"] == "2026-08-01"
    assert canonical[time_field] == "23:30:00"
    assert canonical["duration_minutes"] == 600
    assert canonical.keys().isdisjoint(
        {"end_time", "end_date", "warning", "projection", "time_mode"}
    )


@pytest.mark.parametrize(
    ("model_type", "full_payload_factory"),
    tuple((case[1], case[3]) for case in DETAIL_CASES),
)
def test_all_nine_concrete_models_round_trip_full_canonical_json(
    model_type: DetailsModel,
    full_payload_factory: PayloadFactory,
) -> None:
    model = model_type.model_validate(full_payload_factory())
    canonical = model.model_dump(mode="json")
    reparsed = model_type.model_validate_json(json.dumps(canonical))

    assert reparsed == model
    assert reparsed.model_dump(mode="json") == canonical
    assert set(canonical) == set(model_type.model_fields)


@pytest.mark.parametrize(
    ("kind", "expected_model", "payload_factory"),
    EVENT_DETAILS_CASES,
    ids=[case[0] for case in EVENT_DETAILS_CASES],
)
def test_event_details_selects_each_test_owned_exact_branch(
    kind: str,
    expected_model: DetailsModel,
    payload_factory: PayloadFactory,
) -> None:
    model = EVENT_DETAILS_ADAPTER.validate_python(payload_factory())

    assert kind in EXPECTED_EVENT_KIND_TOKENS
    assert type(model) is expected_model
    assert model.kind == kind


@pytest.mark.parametrize(
    ("kind", "expected_model", "payload_factory"),
    EVENT_DETAILS_CASES,
    ids=[case[0] for case in EVENT_DETAILS_CASES],
)
def test_event_details_rejects_equality_compatible_non_string_kind(
    kind: str,
    expected_model: DetailsModel,
    payload_factory: PayloadFactory,
) -> None:
    del expected_model
    disguised_kind = UserString(kind)
    assert disguised_kind == kind
    assert not isinstance(disguised_kind, str)
    payload = payload_factory()
    payload["kind"] = disguised_kind

    with pytest.raises(ValidationError) as exc_info:
        EVENT_DETAILS_ADAPTER.validate_python(payload)

    errors = exc_info.value.errors(include_url=False)
    assert len(errors) == 1, errors
    assert errors[0]["type"] == "value_error", errors
    assert "value must be a string" in errors[0]["msg"], errors


@pytest.mark.parametrize(
    "invalid_kind",
    (None, "unknown", "Other", " other", "other ", 1, True),
)
def test_event_details_rejects_null_unknown_nonexact_and_wrong_kind(
    invalid_kind: object,
) -> None:
    payload = _valid_other_payload()
    payload["kind"] = invalid_kind

    with pytest.raises(ValidationError) as exc_info:
        EVENT_DETAILS_ADAPTER.validate_python(payload)

    assert exc_info.value.errors(include_url=False)[0]["type"] == "union_tag_invalid"


def test_event_details_rejects_missing_kind() -> None:
    payload = _valid_other_payload()
    del payload["kind"]

    with pytest.raises(ValidationError) as exc_info:
        EVENT_DETAILS_ADAPTER.validate_python(payload)

    assert exc_info.value.errors(include_url=False)[0]["type"] == "union_tag_not_found"


def test_other_is_not_an_unknown_kind_fallback() -> None:
    payload = _valid_other_payload()
    payload["kind"] = "custom_task"

    with pytest.raises(ValidationError) as exc_info:
        EVENT_DETAILS_ADAPTER.validate_python(payload)

    errors = exc_info.value.errors(include_url=False)
    assert errors[0]["type"] == "union_tag_invalid"
    assert all("OtherDetails" not in str(error) for error in errors)


@pytest.mark.parametrize(
    ("payload_factory", "kind", "extra_field", "value"),
    (
        (_valid_train_payload, "train", "gate", "A12"),
        (_valid_dinner_payload, "dinner", "duration_minutes", 60),
        (_valid_other_payload, "other", "recommended_dishes", "Fish"),
        (_valid_attraction_payload, "attraction", "recommended_dishes", "Fish"),
    ),
)
def test_event_details_wrong_branch_fields_are_rejected_by_selected_model(
    payload_factory: PayloadFactory,
    kind: str,
    extra_field: str,
    value: object,
) -> None:
    payload = payload_factory()
    payload[extra_field] = value

    with pytest.raises(ValidationError) as exc_info:
        EVENT_DETAILS_ADAPTER.validate_python(payload)

    _assert_error(
        exc_info,
        (kind, extra_field),
        error_type="extra_forbidden",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("kind", "expected_model", "payload_factory"),
    EVENT_DETAILS_CASES,
    ids=[case[0] for case in EVENT_DETAILS_CASES],
)
def test_all_thirteen_event_details_branches_round_trip_through_union(
    kind: str,
    expected_model: DetailsModel,
    payload_factory: PayloadFactory,
) -> None:
    model = EVENT_DETAILS_ADAPTER.validate_python(payload_factory())
    canonical = EVENT_DETAILS_ADAPTER.dump_python(model, mode="json")
    reparsed = EVENT_DETAILS_ADAPTER.validate_json(json.dumps(canonical))

    assert type(reparsed) is expected_model
    assert reparsed.kind == kind
    assert EVENT_DETAILS_ADAPTER.dump_python(reparsed, mode="json") == canonical


def test_event_details_schema_has_exact_kind_discriminator_and_thirteen_mappings(
) -> None:
    schema = EVENT_DETAILS_ADAPTER.json_schema(mode="validation")
    discriminator = schema["discriminator"]

    assert discriminator["propertyName"] == "kind"
    assert set(discriminator["mapping"]) == set(EXPECTED_EVENT_KIND_TOKENS)
    assert len(schema["oneOf"]) == 13
    assert len({branch["$ref"] for branch in schema["oneOf"]}) == 13
    for kind, class_name in EXPECTED_EVENT_DETAILS_CLASS_NAMES.items():
        assert discriminator["mapping"][kind] == f"#/$defs/{class_name}"


def test_event_details_typing_alias_has_exact_thirteen_concrete_branches() -> None:
    assert typing.get_origin(EventDetails) is typing.Annotated
    union_type, field_info = typing.get_args(EventDetails)
    branches = typing.get_args(union_type)

    assert field_info.discriminator == "kind"
    assert typing.get_origin(union_type) is types.UnionType
    assert len(branches) == 13
    assert len(set(branches)) == 13
    assert frozenset(branches) == EXPECTED_EVENT_DETAILS_MODEL_TYPES


@pytest.mark.parametrize(
    ("model_type", "required_fields", "optional_fields", "expected_kind"),
    tuple(
        (case[1], case[4], case[5], KIND_CASES[index][3])
        for index, case in enumerate(DETAIL_CASES)
    ),
)
def test_05c_json_schema_matches_required_nullable_and_extra_forbid_contract(
    model_type: DetailsModel,
    required_fields: frozenset[str],
    optional_fields: frozenset[str],
    expected_kind: str,
) -> None:
    schema = model_type.model_json_schema(mode="validation")
    properties = schema["properties"]

    assert set(schema["required"]) == required_fields
    assert set(properties) == required_fields | optional_fields
    assert schema["additionalProperties"] is False
    assert properties["kind"]["const"] == expected_kind
    assert properties["kind"]["type"] == "string"
    assert properties["name"]["maxLength"] == 256
    for optional_field in optional_fields:
        assert "null" in _schema_types(properties[optional_field], schema)
    for long_field in {"reservation_details", "recommended_dishes"} & optional_fields:
        assert _schema_has_constraint(properties[long_field], "maxLength", 2000)
    if "duration_minutes" in optional_fields:
        duration_schema = properties["duration_minutes"]
        assert _schema_types(duration_schema, schema) == {"integer", "null"}
        assert _schema_has_constraint(duration_schema, "minimum", 1)


def test_public_pydantic_model_surface_is_exact_and_test_owned_for_05c() -> None:
    actual_names = {
        name
        for name, value in vars(events_module).items()
        if not name.startswith("_")
        and inspect.isclass(value)
        and issubclass(value, BaseModel)
        and value.__module__ == events_module.__name__
    }

    assert actual_names == EXPECTED_PUBLIC_PYDANTIC_MODEL_NAMES


def _unwrap_transparent_type(value: object) -> object:
    seen: set[int] = set()
    current = value
    while id(current) not in seen:
        seen.add(id(current))
        if isinstance(current, typing.TypeAliasType):
            current = current.__value__
            continue
        if typing.get_origin(current) is typing.Annotated:
            arguments = typing.get_args(current)
            if arguments:
                current = arguments[0]
                continue
        break
    return current


def _is_details_union_node(value: object) -> bool:
    node = _unwrap_transparent_type(value)
    if typing.get_origin(node) not in (typing.Union, types.UnionType):
        return False
    return any(
        inspect.isclass(direct)
        and direct in EXPECTED_EVENT_DETAILS_MODEL_TYPES
        for alternative in typing.get_args(node)
        for direct in (_unwrap_transparent_type(alternative),)
    )


def _contains_details_union_node(
    value: object,
    seen: set[int] | None = None,
) -> bool:
    if seen is None:
        seen = set()
    if id(value) in seen:
        return False
    seen.add(id(value))

    node = _unwrap_transparent_type(value)
    if _is_details_union_node(node):
        return True
    return any(
        _contains_details_union_node(argument, seen)
        for argument in typing.get_args(node)
    )


PARTIAL_PEP604_UNION = FlightDetails | TrainDetails
PARTIAL_TYPING_UNION = typing.Union[  # noqa: UP007 - detector control
    FlightDetails,
    TrainDetails,
]
OPTIONAL_DETAILS_UNION = FlightDetails | None
MIXED_DETAILS_UNION = FlightDetails | str
MIXED_OPTIONAL_DETAILS_UNION = FlightDetails | str | None
SECONDARY_EXACT_THIRTEEN_UNION = (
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
    | OtherDetails
)
NAMED_PARTIAL_ALIAS = typing.TypeAliasType(
    "SyntheticPartialDetailsAlias",
    typing.Annotated[PARTIAL_TYPING_UNION, "inner metadata"],
)


@pytest.mark.parametrize(
    "type_expression",
    (
        pytest.param(PARTIAL_PEP604_UNION, id="pep604-partial"),
        pytest.param(PARTIAL_TYPING_UNION, id="typing-partial"),
        pytest.param(OPTIONAL_DETAILS_UNION, id="optional-details"),
        pytest.param(MIXED_DETAILS_UNION, id="mixed-details-string"),
        pytest.param(
            MIXED_OPTIONAL_DETAILS_UNION,
            id="mixed-details-string-none",
        ),
        pytest.param(list[PARTIAL_PEP604_UNION], id="generic-list"),
        pytest.param(
            tuple[str, list[PARTIAL_PEP604_UNION]],
            id="deep-tuple-list",
        ),
        pytest.param(
            typing.Annotated[list[PARTIAL_PEP604_UNION], "outer metadata"],
            id="annotated-generic",
        ),
        pytest.param(NAMED_PARTIAL_ALIAS, id="type-alias-type"),
        pytest.param(SECONDARY_EXACT_THIRTEEN_UNION, id="secondary-thirteen"),
        pytest.param(list[EventDetails], id="wrapped-canonical-alias"),
    ),
)
def test_details_alias_detector_positive_controls(type_expression: object) -> None:
    assert _contains_details_union_node(type_expression)


@pytest.mark.parametrize(
    "type_expression",
    (
        pytest.param(str | None, id="optional-string"),
        pytest.param(int | str, id="unrelated-union"),
        pytest.param(list[str | None], id="wrapped-unrelated-union"),
        pytest.param(
            typing.Annotated[list[str | None], "unrelated metadata"],
            id="annotated-unrelated",
        ),
        pytest.param(
            tuple[FlightDetails, TrainDetails, FerryDetails, LodgingDetails],
            id="model-tuple-without-union",
        ),
        pytest.param(list[FlightDetails], id="single-model-list"),
        pytest.param(dict[str, TrainDetails], id="single-model-dict"),
        pytest.param(tuple[str, list[int]], id="plain-generic"),
    ),
)
def test_details_alias_detector_negative_controls(type_expression: object) -> None:
    assert not _contains_details_union_node(type_expression)


def _is_forbidden_public_details_alias(name: str, value: object) -> bool:
    if not _contains_details_union_node(value):
        return False
    return not (
        name == "EventDetails"
        and value is EventDetails
        and vars(events_module).get("EventDetails") is value
    )


def test_event_details_is_the_only_canonical_public_details_alias() -> None:
    assert vars(events_module)["EventDetails"] is EventDetails
    assert _is_details_union_node(EventDetails)
    assert not _is_forbidden_public_details_alias("EventDetails", EventDetails)

    offenders = {
        name
        for name, value in vars(events_module).items()
        if not name.startswith("_")
        and _is_forbidden_public_details_alias(name, value)
    }
    assert offenders == set()


@pytest.mark.parametrize(
    ("synthetic_name", "synthetic_value"),
    (
        ("PartialDetails", PARTIAL_PEP604_UNION),
        ("OptionalDetails", OPTIONAL_DETAILS_UNION),
        ("MixedDetails", MIXED_DETAILS_UNION),
        ("WrappedDetails", list[PARTIAL_PEP604_UNION]),
        ("NamedDetails", NAMED_PARTIAL_ALIAS),
        ("SecondaryEventDetails", SECONDARY_EXACT_THIRTEEN_UNION),
        ("AliasOfCanonical", EventDetails),
        ("WrappedCanonical", list[EventDetails]),
    ),
)
def test_secondary_public_details_aliases_are_forbidden_synthetic_controls(
    synthetic_name: str,
    synthetic_value: object,
) -> None:
    assert _is_forbidden_public_details_alias(synthetic_name, synthetic_value)


def _is_event_details_adapter(value: object) -> bool:
    return isinstance(value, TypeAdapter) and _contains_details_union_node(
        getattr(value, "_type", None)
    )


def _is_event_details_registry(value: object) -> bool:
    if not isinstance(value, Mapping):
        return False
    return any(
        isinstance(kind, str)
        and kind in EXPECTED_EVENT_KIND_TOKENS
        and inspect.isclass(model)
        and model in EXPECTED_EVENT_DETAILS_MODEL_TYPES
        for kind, model in value.items()
    )


def _is_forbidden_public_adapter_or_registry(value: object) -> bool:
    return _is_event_details_adapter(value) or _is_event_details_registry(value)


def test_public_adapter_and_registry_detector_positive_controls() -> None:
    synthetic_adapter = TypeAdapter(EventDetails)
    synthetic_registry = {
        "flight": FlightDetails,
        "attraction": AttractionDetails,
    }

    assert _is_forbidden_public_adapter_or_registry(synthetic_adapter)
    assert _is_forbidden_public_adapter_or_registry(synthetic_registry)


@pytest.mark.parametrize(
    "unrelated_public_value",
    (
        pytest.param("triptrack", id="string"),
        pytest.param(1, id="integer"),
        pytest.param({"source": "test"}, id="metadata-dict"),
        pytest.param(str | None, id="optional-text-alias"),
        pytest.param(TypeAdapter(str), id="unrelated-adapter"),
    ),
)
def test_public_adapter_and_registry_detector_negative_controls(
    unrelated_public_value: object,
) -> None:
    assert not _is_forbidden_public_adapter_or_registry(unrelated_public_value)


def test_no_public_event_details_adapter_or_dispatch_registry_is_published() -> None:
    offenders = {
        name
        for name, value in vars(events_module).items()
        if not name.startswith("_")
        and _is_forbidden_public_adapter_or_registry(value)
    }

    assert offenders == set()


def test_canonical_05c_dumps_contain_no_common_version_or_service_truth() -> None:
    forbidden_fields = {name for name, _ in COMMON_AND_SERVICE_EXTRAS}

    for _, model_type, _, full_payload_factory, _, _ in DETAIL_CASES:
        canonical = model_type.model_validate(
            full_payload_factory()
        ).model_dump(mode="json")
        assert canonical.keys().isdisjoint(forbidden_fields)
        assert "name" in canonical


def test_test_owned_contract_constants_cover_exact_expected_domains() -> None:
    assert len(DETAIL_CASES) == 9
    assert len(EXPECTED_05C_KIND_TOKENS) == 9
    assert len(EVENT_DETAILS_CASES) == 13
    assert len(EXPECTED_EVENT_DETAILS_MODEL_TYPES) == 13
    assert set(EXPECTED_EVENT_DETAILS_CLASS_NAMES) == set(EXPECTED_EVENT_KIND_TOKENS)
    assert EXPECTED_RESERVATION_STATUS_TOKENS == (
        "not_required",
        "recommended",
        "required",
        "reserved",
    )
    assert CommonEventCreate.__name__ in EXPECTED_PUBLIC_PYDANTIC_MODEL_NAMES
    assert CommonEventUpdate.__name__ in EXPECTED_PUBLIC_PYDANTIC_MODEL_NAMES
    assert CommonEventPersisted.__name__ in EXPECTED_PUBLIC_PYDANTIC_MODEL_NAMES
