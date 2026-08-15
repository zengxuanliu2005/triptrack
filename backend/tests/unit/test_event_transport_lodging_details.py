from __future__ import annotations

import inspect
import json
import types
import typing
from collections import UserString
from collections.abc import Callable
from datetime import UTC, date, datetime, time
from zoneinfo import ZoneInfo

import pytest
from pydantic import BaseModel, ValidationError

import app.models.events as events_module
from app.models.core import ApiModel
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
)

PayloadFactory = Callable[[], dict[str, object]]
DetailsModel = type[ApiModel]

REQUIRED_05A_05B_PYDANTIC_MODEL_NAMES = frozenset(
    {
        "CommonEventCreate",
        "CommonEventUpdate",
        "CommonEventPersisted",
        "FlightDetails",
        "TrainDetails",
        "FerryDetails",
        "LodgingDetails",
    }
)
EVENT_DETAILS_MODEL_TYPES = frozenset(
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

FLIGHT_REQUIRED_FIELDS = frozenset(
    {
        "kind",
        "flight_number",
        "origin_name",
        "destination_name",
        "departure_date",
        "departure_time",
        "arrival_date",
        "arrival_time",
    }
)
FLIGHT_OPTIONAL_FIELDS = frozenset(
    {
        "origin_timezone",
        "destination_timezone",
        "origin_terminal",
        "destination_terminal",
        "gate",
        "seat",
        "cabin",
        "booking_reference",
    }
)
TRAIN_REQUIRED_FIELDS = frozenset(
    {
        "kind",
        "train_number",
        "origin_name",
        "destination_name",
        "departure_date",
        "departure_time",
        "arrival_date",
        "arrival_time",
    }
)
TRAIN_OPTIONAL_FIELDS = frozenset(
    {
        "origin_timezone",
        "destination_timezone",
        "carriage",
        "seat",
        "ticket_gate",
        "booking_reference",
    }
)
FERRY_REQUIRED_FIELDS = frozenset(
    {
        "kind",
        "service_or_route",
        "origin_name",
        "destination_name",
        "departure_date",
        "departure_time",
        "arrival_date",
        "arrival_time",
    }
)
FERRY_OPTIONAL_FIELDS = frozenset(
    {
        "origin_timezone",
        "destination_timezone",
        "seat_or_cabin",
        "booking_reference",
    }
)
LODGING_REQUIRED_FIELDS = frozenset(
    {
        "kind",
        "name",
        "check_in_date",
        "check_in_time",
        "check_out_date",
        "check_out_time",
    }
)
LODGING_OPTIONAL_FIELDS = frozenset(
    {
        "room_type",
        "booking_reference",
        "phone",
        "check_in_instructions",
    }
)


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
        "check_out_date": "2026-01-15",
        "check_out_time": "16:00:00",
    }


def _full_flight_payload() -> dict[str, object]:
    payload = _valid_flight_payload()
    payload.update(
        origin_timezone="Asia/Shanghai",
        destination_timezone="Asia/Shanghai",
        origin_terminal="T2",
        destination_terminal="T3",
        gate="A12",
        seat="18A",
        cabin="Economy",
        booking_reference="ABC123",
    )
    return payload


def _full_train_payload() -> dict[str, object]:
    payload = _valid_train_payload()
    payload.update(
        origin_timezone="Asia/Shanghai",
        destination_timezone="Asia/Shanghai",
        carriage="08",
        seat="12A",
        ticket_gate="Gate 3",
        booking_reference="TRAIN-REF",
    )
    return payload


def _full_ferry_payload() -> dict[str, object]:
    payload = _valid_ferry_payload()
    payload.update(
        origin_timezone="Asia/Shanghai",
        destination_timezone="Asia/Shanghai",
        seat_or_cabin="Deck 2 Seat 4",
        booking_reference="FERRY-REF",
    )
    return payload


def _full_lodging_payload() -> dict[str, object]:
    payload = _valid_lodging_payload()
    payload.update(
        room_type="Family Room",
        booking_reference="LODGE-REF",
        phone="+86 (0)871 1234 5678 ext. 9",
        check_in_instructions=" Call on arrival. ",
    )
    return payload


DETAIL_CASES = (
    (
        "flight",
        FlightDetails,
        _valid_flight_payload,
        _full_flight_payload,
        FLIGHT_REQUIRED_FIELDS,
        FLIGHT_OPTIONAL_FIELDS,
    ),
    (
        "train",
        TrainDetails,
        _valid_train_payload,
        _full_train_payload,
        TRAIN_REQUIRED_FIELDS,
        TRAIN_OPTIONAL_FIELDS,
    ),
    (
        "ferry",
        FerryDetails,
        _valid_ferry_payload,
        _full_ferry_payload,
        FERRY_REQUIRED_FIELDS,
        FERRY_OPTIONAL_FIELDS,
    ),
    (
        "lodging",
        LodgingDetails,
        _valid_lodging_payload,
        _full_lodging_payload,
        LODGING_REQUIRED_FIELDS,
        LODGING_OPTIONAL_FIELDS,
    ),
)
TRANSPORT_CASES = (
    ("flight", FlightDetails, _valid_flight_payload),
    ("train", TrainDetails, _valid_train_payload),
    ("ferry", FerryDetails, _valid_ferry_payload),
)
KIND_CASES = (
    ("flight", FlightDetails, _valid_flight_payload, "flight"),
    ("train", TrainDetails, _valid_train_payload, "train"),
    ("ferry", FerryDetails, _valid_ferry_payload, "ferry"),
    ("lodging", LodgingDetails, _valid_lodging_payload, "lodging"),
)
KIND_STRING_REJECTION_CASES = (
    ("flight", FlightDetails, _valid_flight_payload, "Flight"),
    ("flight", FlightDetails, _valid_flight_payload, "FLIGHT"),
    ("flight", FlightDetails, _valid_flight_payload, " flight"),
    ("flight", FlightDetails, _valid_flight_payload, "flight "),
    ("flight", FlightDetails, _valid_flight_payload, "train"),
    ("flight", FlightDetails, _valid_flight_payload, "ferry"),
    ("flight", FlightDetails, _valid_flight_payload, "lodging"),
    ("train", TrainDetails, _valid_train_payload, "Train"),
    ("train", TrainDetails, _valid_train_payload, "TRAIN"),
    ("train", TrainDetails, _valid_train_payload, " train"),
    ("train", TrainDetails, _valid_train_payload, "train "),
    ("train", TrainDetails, _valid_train_payload, "flight"),
    ("train", TrainDetails, _valid_train_payload, "ferry"),
    ("train", TrainDetails, _valid_train_payload, "lodging"),
    ("ferry", FerryDetails, _valid_ferry_payload, "Ferry"),
    ("ferry", FerryDetails, _valid_ferry_payload, "FERRY"),
    ("ferry", FerryDetails, _valid_ferry_payload, " ferry"),
    ("ferry", FerryDetails, _valid_ferry_payload, "ferry "),
    ("ferry", FerryDetails, _valid_ferry_payload, "flight"),
    ("ferry", FerryDetails, _valid_ferry_payload, "train"),
    ("ferry", FerryDetails, _valid_ferry_payload, "lodging"),
    ("lodging", LodgingDetails, _valid_lodging_payload, "Lodging"),
    ("lodging", LodgingDetails, _valid_lodging_payload, "LODGING"),
    ("lodging", LodgingDetails, _valid_lodging_payload, " lodging"),
    ("lodging", LodgingDetails, _valid_lodging_payload, "lodging "),
    ("lodging", LodgingDetails, _valid_lodging_payload, "flight"),
    ("lodging", LodgingDetails, _valid_lodging_payload, "train"),
    ("lodging", LodgingDetails, _valid_lodging_payload, "ferry"),
)

SHORT_STRING_FIELDS = (
    (
        "flight",
        FlightDetails,
        _valid_flight_payload,
        (
            "flight_number",
            "origin_name",
            "destination_name",
            "origin_terminal",
            "destination_terminal",
            "gate",
            "seat",
            "cabin",
            "booking_reference",
        ),
    ),
    (
        "train",
        TrainDetails,
        _valid_train_payload,
        (
            "train_number",
            "origin_name",
            "destination_name",
            "carriage",
            "seat",
            "ticket_gate",
            "booking_reference",
        ),
    ),
    (
        "ferry",
        FerryDetails,
        _valid_ferry_payload,
        (
            "service_or_route",
            "origin_name",
            "destination_name",
            "seat_or_cabin",
            "booking_reference",
        ),
    ),
    (
        "lodging",
        LodgingDetails,
        _valid_lodging_payload,
        ("name", "room_type", "booking_reference", "phone"),
    ),
)
SHORT_STRING_CASES = tuple(
    (name, model_type, payload_factory, field_name)
    for name, model_type, payload_factory, field_names in SHORT_STRING_FIELDS
    for field_name in field_names
)
BUSINESS_STRING_CASES = SHORT_STRING_CASES + (
    (
        "lodging",
        LodgingDetails,
        _valid_lodging_payload,
        "check_in_instructions",
    ),
)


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


def _validation_schema_types(
    field_schema: object,
    root_schema: dict[str, object],
) -> set[str]:
    types: set[str] = set()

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
            types.add(schema_type)
        elif isinstance(schema_type, list):
            types.update(item for item in schema_type if isinstance(item, str))
        for branch_name in ("anyOf", "oneOf", "allOf"):
            branches = schema.get(branch_name)
            if isinstance(branches, list):
                for branch in branches:
                    collect(branch)

    collect(field_schema)
    return types


def _independent_local_mapping_count(
    local_date: date,
    local_time: time,
    timezone_name: str,
) -> int:
    """Test-side fixed-fixture proof; deliberately does not call production code."""
    naive_local = datetime(
        local_date.year,
        local_date.month,
        local_date.day,
        local_time.hour,
        local_time.minute,
        local_time.second,
    )
    timezone = ZoneInfo(timezone_name)
    instants: set[datetime] = set()
    for fold in (0, 1):
        candidate = naive_local.replace(tzinfo=timezone, fold=fold)
        instant = candidate.astimezone(UTC)
        round_trip = instant.astimezone(timezone).replace(tzinfo=None, fold=0)
        if round_trip == naive_local:
            instants.add(instant)
    return len(instants)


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
        inspect.isclass(direct) and direct in EVENT_DETAILS_MODEL_TYPES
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
def test_each_concrete_model_has_its_exact_test_owned_field_surface(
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
    ("name", "model_type", "payload_factory", "missing_field"),
    tuple(
        (name, model_type, payload_factory, field_name)
        for (
            name,
            model_type,
            payload_factory,
            _full_payload_factory,
            required_fields,
            _optional_fields,
        ) in DETAIL_CASES
        for field_name in sorted(required_fields)
    ),
)
def test_every_required_field_rejects_omission(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    missing_field: str,
) -> None:
    del name
    payload = payload_factory()
    del payload[missing_field]

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (missing_field,), error_type="missing", only_error=True)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "null_field"),
    tuple(
        (name, model_type, payload_factory, field_name)
        for (
            name,
            model_type,
            payload_factory,
            _full_payload_factory,
            required_fields,
            _optional_fields,
        ) in DETAIL_CASES
        for field_name in sorted(required_fields)
    ),
)
def test_every_required_field_rejects_explicit_null(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    null_field: str,
) -> None:
    del name
    payload = payload_factory()
    payload[null_field] = None

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (null_field,), only_error=True)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "optional_field"),
    tuple(
        (name, model_type, payload_factory, field_name)
        for (
            name,
            model_type,
            payload_factory,
            _full_payload_factory,
            _required_fields,
            optional_fields,
        ) in DETAIL_CASES
        for field_name in sorted(optional_fields)
    ),
)
def test_every_optional_field_collapses_omitted_and_null_to_same_domain_dump(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    optional_field: str,
) -> None:
    del name
    omitted_model = model_type.model_validate(payload_factory())
    explicit_payload = payload_factory()
    explicit_payload[optional_field] = None
    explicit_null_model = model_type.model_validate(explicit_payload)

    omitted_dump = omitted_model.model_dump(mode="json")
    explicit_dump = explicit_null_model.model_dump(mode="json")

    assert getattr(omitted_model, optional_field) is None
    assert getattr(explicit_null_model, optional_field) is None
    assert omitted_dump == explicit_dump
    assert optional_field in omitted_dump
    assert omitted_dump[optional_field] is None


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
def test_canonical_dump_includes_every_optional_null_and_round_trips(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    full_payload_factory: PayloadFactory,
    required_fields: frozenset[str],
    optional_fields: frozenset[str],
) -> None:
    del name, full_payload_factory
    model = model_type.model_validate(payload_factory())
    canonical_dump = model.model_dump(mode="json")

    assert set(canonical_dump) == required_fields | optional_fields
    assert all(canonical_dump[field_name] is None for field_name in optional_fields)
    assert model_type.model_validate(canonical_dump).model_dump(mode="json") == (
        canonical_dump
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
def test_full_json_dump_round_trip_preserves_domain_values(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    full_payload_factory: PayloadFactory,
    required_fields: frozenset[str],
    optional_fields: frozenset[str],
) -> None:
    del name, payload_factory, required_fields, optional_fields
    model = model_type.model_validate(full_payload_factory())
    canonical_dump = model.model_dump(mode="json")
    reparsed = model_type.model_validate_json(json.dumps(canonical_dump))

    assert reparsed == model
    assert reparsed.model_dump(mode="json") == canonical_dump


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "expected_kind"),
    KIND_CASES,
    ids=("flight", "train", "ferry", "lodging"),
)
@pytest.mark.parametrize(
    "invalid_kind",
    (
        "wrong",
        "transport",
        "other",
        1,
        1.0,
        True,
        b"flight",
        ["flight"],
        {"kind": "flight"},
    ),
)
def test_kind_is_required_exact_literal_without_coercion_or_normalization(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_kind: str,
    invalid_kind: object,
) -> None:
    del name
    if invalid_kind == expected_kind:
        pytest.fail("invalid kind fixture unexpectedly equals the exact token")
    payload = payload_factory()
    payload["kind"] = invalid_kind

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("kind",), only_error=True)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "expected_kind"),
    KIND_CASES,
    ids=("flight", "train", "ferry", "lodging"),
)
def test_each_kind_rejects_equality_compatible_non_string(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_kind: str,
) -> None:
    del name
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


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "invalid_kind"),
    KIND_STRING_REJECTION_CASES,
)
def test_each_kind_rejects_own_normalized_variants_and_other_exact_tokens(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    invalid_kind: str,
) -> None:
    del name
    payload = payload_factory()
    payload["kind"] = invalid_kind

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, ("kind",), only_error=True)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "expected_kind"),
    KIND_CASES,
    ids=("flight", "train", "ferry", "lodging"),
)
def test_kind_json_schema_reports_exact_const_string(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    expected_kind: str,
) -> None:
    del name, payload_factory
    schema = model_type.model_json_schema(mode="validation")
    kind_schema = schema["properties"]["kind"]

    assert kind_schema["const"] == expected_kind
    assert kind_schema["type"] == "string"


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
    ("name", "model_type", "payload_factory", "field_name"),
    BUSINESS_STRING_CASES,
)
@pytest.mark.parametrize("invalid_value", INVALID_BUSINESS_STRING_VALUES)
def test_every_business_string_field_rejects_non_string_coercion(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    invalid_value: object,
) -> None:
    del name
    payload = payload_factory()
    payload[field_name] = invalid_value

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (field_name,), only_error=True)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "field_name"),
    BUSINESS_STRING_CASES,
)
@pytest.mark.parametrize(
    "blank_value",
    (
        "",
        " ",
        "\t",
        "\n",
        " \t\n ",
        "\u3000",
        "\u3000\u3000",
        " \t\u3000\n",
    ),
)
def test_every_business_string_field_rejects_unicode_whitespace_only(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    blank_value: str,
) -> None:
    del name
    payload = payload_factory()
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
    ("name", "model_type", "payload_factory", "field_name"),
    BUSINESS_STRING_CASES,
)
@pytest.mark.parametrize(
    "preserved_value",
    ("ABC", " ABC ", "A B", "\u3000A\u3000"),
)
def test_every_business_string_field_preserves_nonblank_original_value(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    preserved_value: str,
) -> None:
    del name
    payload = payload_factory()
    payload[field_name] = preserved_value

    model = model_type.model_validate(payload)

    assert getattr(model, field_name) == preserved_value
    assert model.model_dump(mode="json")[field_name] == preserved_value


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory", "field_name"),
    SHORT_STRING_CASES,
)
@pytest.mark.parametrize(
    ("value", "accepted"),
    (
        ("A" * 256, True),
        ("A" * 257, False),
        ("你" * 256, True),
        ("你" * 257, False),
    ),
    ids=("ascii-256", "ascii-257", "unicode-256", "unicode-257"),
)
def test_every_short_business_string_counts_original_unicode_code_points(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    value: str,
    accepted: bool,
) -> None:
    del name
    payload = payload_factory()
    payload[field_name] = value

    if accepted:
        model = model_type.model_validate(payload)
        assert getattr(model, field_name) == value
        return

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)
    _assert_error(exc_info, (field_name,), error_type="too_long", only_error=True)


@pytest.mark.parametrize(
    ("value", "accepted"),
    (
        ("A" * 2000, True),
        ("A" * 2001, False),
        ("你" * 2000, True),
        ("你" * 2001, False),
    ),
    ids=("ascii-2000", "ascii-2001", "unicode-2000", "unicode-2001"),
)
def test_check_in_instructions_counts_original_unicode_code_points(
    value: str,
    accepted: bool,
) -> None:
    payload = _valid_lodging_payload()
    payload["check_in_instructions"] = value

    if accepted:
        model = LodgingDetails.model_validate(payload)
        assert model.check_in_instructions == value
        return

    with pytest.raises(ValidationError) as exc_info:
        LodgingDetails.model_validate(payload)
    _assert_error(
        exc_info,
        ("check_in_instructions",),
        error_type="too_long",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("value", "accepted"),
    (
        pytest.param(" " + ("A" * 255), True, id="original-256-with-space"),
        pytest.param(" " + ("A" * 256), False, id="original-257-trims-to-256"),
        pytest.param("e\u0301" * 128, True, id="combining-256-code-points"),
        pytest.param(
            ("e\u0301" * 128) + "x",
            False,
            id="combining-257-code-points",
        ),
    ),
)
def test_short_string_length_uses_original_code_points_not_trim_or_graphemes(
    value: str,
    accepted: bool,
) -> None:
    payload = _valid_flight_payload()
    payload["flight_number"] = value

    assert len(value) == (256 if accepted else 257)
    if accepted:
        model = FlightDetails.model_validate(payload)
        assert model.flight_number == value
        return

    with pytest.raises(ValidationError) as exc_info:
        FlightDetails.model_validate(payload)
    _assert_error(
        exc_info,
        ("flight_number",),
        error_type="too_long",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("value", "accepted"),
    (
        pytest.param(" " + ("A" * 1999), True, id="original-2000-with-space"),
        pytest.param(" " + ("A" * 2000), False, id="original-2001-trims-to-2000"),
        pytest.param("e\u0301" * 1000, True, id="combining-2000-code-points"),
        pytest.param(
            ("e\u0301" * 1000) + "x",
            False,
            id="combining-2001-code-points",
        ),
    ),
)
def test_instructions_length_uses_original_code_points_not_trim_or_graphemes(
    value: str,
    accepted: bool,
) -> None:
    payload = _valid_lodging_payload()
    payload["check_in_instructions"] = value

    assert len(value) == (2000 if accepted else 2001)
    if accepted:
        model = LodgingDetails.model_validate(payload)
        assert model.check_in_instructions == value
        return

    with pytest.raises(ValidationError) as exc_info:
        LodgingDetails.model_validate(payload)
    _assert_error(
        exc_info,
        ("check_in_instructions",),
        error_type="too_long",
        only_error=True,
    )


def test_phone_is_only_a_strict_nonblank_short_business_string() -> None:
    phone = " not-a-normalized-number +86 (0) 123 ext. ABC "
    payload = _valid_lodging_payload()
    payload["phone"] = phone

    model = LodgingDetails.model_validate(payload)

    assert model.phone == phone


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "extra_field", "value"),
    (
        (FlightDetails, _valid_flight_payload, "carriage", "08"),
        (TrainDetails, _valid_train_payload, "gate", "A12"),
        (FerryDetails, _valid_ferry_payload, "ticket_gate", "Gate 3"),
        (LodgingDetails, _valid_lodging_payload, "departure_date", "2026-01-15"),
        (FlightDetails, _valid_flight_payload, "room_type", "Family Room"),
    ),
    ids=(
        "flight-rejects-train-field",
        "train-rejects-flight-field",
        "ferry-rejects-train-field",
        "lodging-rejects-transport-field",
        "transport-rejects-lodging-field",
    ),
)
def test_representative_cross_subtype_fields_fail_as_isolated_extras(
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


@pytest.mark.parametrize(
    ("extra_field", "value"),
    (
        ("category", "transport"),
        ("subtype", "flight"),
        ("title", "Client title"),
        ("notes", "Event note"),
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
        ("created_at", "2026-01-15T00:00:00.000Z"),
        ("updated_at", "2026-01-15T00:00:00.000Z"),
        ("time_mode", "fixed"),
        ("id", "550e8400-e29b-41d4-a716-446655440000"),
        ("trip_id", "6ba7b810-9dad-41d1-80b4-00c04fd430c8"),
    ),
)
def test_common_and_service_owned_fields_are_not_details_fields(
    extra_field: str,
    value: object,
) -> None:
    payload = _valid_flight_payload()
    payload[extra_field] = value

    with pytest.raises(ValidationError) as exc_info:
        FlightDetails.model_validate(payload)

    _assert_error(
        exc_info,
        (extra_field,),
        error_type="extra_forbidden",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("model_type", "payload_factory", "extra_field"),
    (
        (FlightDetails, _valid_flight_payload, "check_in_deadline"),
        (FlightDetails, _valid_flight_payload, "suggested_airport_arrival"),
        (FerryDetails, _valid_ferry_payload, "suggested_terminal_arrival"),
    ),
)
def test_deferred_operational_times_are_forbidden_extras(
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    extra_field: str,
) -> None:
    payload = payload_factory()
    payload[extra_field] = "08:00:00"

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (extra_field,),
        error_type="extra_forbidden",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("extra_field", "value"),
    (
        ("duration", 60),
        ("duration_minutes", 60),
        ("provider", "amap"),
        ("provider_raw", {"untrusted": True}),
        ("raw_payload", {"untrusted": True}),
        ("carrier", "Example Air"),
        ("operator", "Example Rail"),
        ("address", "Example address"),
        ("url", "https://example.com"),
        ("reservation_status", "confirmed"),
        ("confirmation_number", "CONFIRM"),
        ("room_number", "302"),
        ("fold", 0),
        ("utc_offset", "+08:00"),
    ),
)
def test_provider_reservation_projection_and_unfrozen_fields_are_forbidden(
    extra_field: str,
    value: object,
) -> None:
    payload = _valid_flight_payload()
    payload[extra_field] = value

    with pytest.raises(ValidationError) as exc_info:
        FlightDetails.model_validate(payload)

    _assert_error(
        exc_info,
        (extra_field,),
        error_type="extra_forbidden",
        only_error=True,
    )


def test_lodging_has_no_timezone_dst_or_duration_surface() -> None:
    for extra_field, value in (
        ("timezone", "America/New_York"),
        ("origin_timezone", "America/New_York"),
        ("destination_timezone", "America/New_York"),
        ("duration", 3600),
    ):
        payload = _valid_lodging_payload()
        payload[extra_field] = value
        with pytest.raises(ValidationError) as exc_info:
            LodgingDetails.model_validate(payload)
        _assert_error(
            exc_info,
            (extra_field,),
            error_type="extra_forbidden",
            only_error=True,
        )


def test_05a_and_05b_public_pydantic_models_remain_published() -> None:
    actual_names = {
        name
        for name, value in vars(events_module).items()
        if not name.startswith("_")
        and inspect.isclass(value)
        and issubclass(value, BaseModel)
        and value.__module__ == events_module.__name__
    }

    assert actual_names >= REQUIRED_05A_05B_PYDANTIC_MODEL_NAMES


FOUR_BRANCH_PEP604_UNION = (
    FlightDetails | TrainDetails | FerryDetails | LodgingDetails
)
FOUR_BRANCH_TYPING_UNION = typing.Union[  # noqa: UP007 - exercise Union aliases
    FlightDetails,
    TrainDetails,
    FerryDetails,
    LodgingDetails,
]
FOUR_BRANCH_ANNOTATED_UNION = typing.Annotated[
    FOUR_BRANCH_TYPING_UNION,
    "kind discriminator",
]
FOUR_BRANCH_NAMED_ALIAS = typing.TypeAliasType(
    "SyntheticDetailsAlias",
    FOUR_BRANCH_ANNOTATED_UNION,
)
NINE_BRANCH_05C_UNION = (
    AttractionDetails
    | CheckInSpotDetails
    | ExperienceDetails
    | BreakfastDetails
    | LunchDetails
    | DinnerDetails
    | CafeDetails
    | OtherDiningDetails
    | OtherDetails
)
SECONDARY_THIRTEEN_BRANCH_UNION = FOUR_BRANCH_PEP604_UNION | NINE_BRANCH_05C_UNION


@pytest.mark.parametrize(
    "type_expression",
    (
        pytest.param(FOUR_BRANCH_PEP604_UNION, id="pep604"),
        pytest.param(FOUR_BRANCH_TYPING_UNION, id="typing-union"),
        pytest.param(FOUR_BRANCH_ANNOTATED_UNION, id="annotated"),
        pytest.param(FOUR_BRANCH_NAMED_ALIAS, id="type-alias-type"),
        pytest.param(list[FOUR_BRANCH_PEP604_UNION], id="list-wrapper"),
        pytest.param(
            typing.Annotated[list[FOUR_BRANCH_PEP604_UNION], "outer metadata"],
            id="annotated-list-wrapper",
        ),
        pytest.param(
            tuple[str, list[FOUR_BRANCH_PEP604_UNION]],
            id="nested-tuple-list-wrapper",
        ),
        pytest.param(FlightDetails | TrainDetails, id="two-model-partial"),
        pytest.param(FlightDetails | None, id="optional-details"),
        pytest.param(FlightDetails | str, id="mixed-details-string"),
        pytest.param(NINE_BRANCH_05C_UNION, id="nine-model-05c-union"),
        pytest.param(
            SECONDARY_THIRTEEN_BRANCH_UNION,
            id="secondary-thirteen-union",
        ),
        pytest.param(list[EventDetails], id="wrapped-canonical-event-details"),
    ),
)
def test_partial_union_detector_finds_four_branch_union_at_any_type_depth(
    type_expression: object,
) -> None:
    assert _contains_details_union_node(type_expression)


@pytest.mark.parametrize(
    "type_expression",
    (
        pytest.param(str | None, id="unrelated-union"),
        pytest.param(int | str, id="unrelated-two-type-union"),
        pytest.param(list[str | None], id="wrapped-unrelated-union"),
        pytest.param(
            typing.Annotated[list[str | None], "unrelated metadata"],
            id="annotated-wrapped-unrelated-union",
        ),
        pytest.param(
            tuple[FlightDetails, TrainDetails, FerryDetails, LodgingDetails],
            id="four-model-non-union-tuple",
        ),
        pytest.param(
            list[FlightDetails],
            id="single-model-list",
        ),
        pytest.param(
            dict[str, TrainDetails],
            id="single-model-dict",
        ),
    ),
)
def test_partial_union_detector_avoids_unrelated_or_non_union_false_positives(
    type_expression: object,
) -> None:
    assert not _contains_details_union_node(type_expression)


def test_no_public_four_branch_partial_union_is_published_under_any_name() -> None:
    offenders = {
        name
        for name, value in vars(events_module).items()
        if not name.startswith("_")
        and _contains_details_union_node(value)
        and not (name == "EventDetails" and value is EventDetails)
    }

    assert offenders == set()


@pytest.mark.parametrize(
    ("model_type", "required_string", "optional_string"),
    (
        (FlightDetails, "flight_number", "gate"),
        (TrainDetails, "train_number", "carriage"),
        (FerryDetails, "service_or_route", "seat_or_cabin"),
        (LodgingDetails, "name", "room_type"),
    ),
)
def test_json_schema_reports_business_strings_and_nullable_optionals_truthfully(
    model_type: DetailsModel,
    required_string: str,
    optional_string: str,
) -> None:
    schema = model_type.model_json_schema(mode="validation")
    properties = schema["properties"]

    assert _validation_schema_types(properties[required_string], schema) == {"string"}
    assert _validation_schema_types(properties[optional_string], schema) == {
        "string",
        "null",
    }


def test_json_schema_reuses_date_time_and_timezone_input_shapes() -> None:
    schema = FlightDetails.model_json_schema(mode="validation")
    properties = schema["properties"]

    assert _validation_schema_types(properties["departure_date"], schema) == {
        "string"
    }
    assert _validation_schema_types(properties["departure_time"], schema) == {
        "string"
    }
    assert _validation_schema_types(properties["origin_timezone"], schema) == {
        "string",
        "null",
    }


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
def test_transport_fields_compose_committed_local_primitives(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date=date(2026, 1, 15),
        departure_time=time(10, 0, 5),
        arrival_date=date(2026, 1, 15),
        arrival_time=time(11, 0, 5),
        origin_timezone="Asia/Shanghai",
        destination_timezone="Asia/Shanghai",
    )

    model = model_type.model_validate(payload)
    canonical_dump = model.model_dump(mode="json")

    assert model.departure_date == date(2026, 1, 15)
    assert model.departure_time == time(10, 0, 5)
    assert model.origin_timezone == "Asia/Shanghai"
    assert canonical_dump["departure_date"] == "2026-01-15"
    assert canonical_dump["departure_time"] == "10:00:05"
    assert canonical_dump["origin_timezone"] == "Asia/Shanghai"


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize(
    ("field_name", "invalid_value"),
    (
        ("departure_date", "2026-1-15"),
        ("arrival_date", "2026-02-30"),
        ("departure_time", "10:00"),
        ("arrival_time", "11:00:00.1"),
        ("origin_timezone", "+08:00"),
        ("destination_timezone", "Mars/Olympus"),
    ),
)
def test_transport_fields_keep_05a_lexical_and_timezone_boundaries(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    field_name: str,
    invalid_value: object,
) -> None:
    del name
    payload = payload_factory()
    payload[field_name] = invalid_value

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(exc_info, (field_name,), only_error=True)


TIMEZONE_STATES = (
    pytest.param(None, None, id="both-missing"),
    pytest.param("Asia/Tokyo", None, id="origin-only"),
    pytest.param(None, "America/Los_Angeles", id="destination-only"),
    pytest.param(
        "Asia/Tokyo",
        "America/Los_Angeles",
        id="both-present",
    ),
)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize(
    ("origin_timezone", "destination_timezone"),
    TIMEZONE_STATES,
)
def test_arrival_local_date_before_departure_is_always_rejected_first(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    origin_timezone: str | None,
    destination_timezone: str | None,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date="2026-01-02",
        departure_time="00:30:00",
        arrival_date="2026-01-01",
        arrival_time="23:30:00",
        origin_timezone=origin_timezone,
        destination_timezone=destination_timezone,
    )

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="arrival_date must not be earlier",
        only_error=True,
    )


MISSING_TIMEZONE_STATES = (
    pytest.param(None, None, id="both-missing"),
    pytest.param("Asia/Shanghai", None, id="origin-only"),
    pytest.param(None, "Europe/London", id="destination-only"),
)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize(
    ("origin_timezone", "destination_timezone"),
    MISSING_TIMEZONE_STATES,
)
@pytest.mark.parametrize("arrival_time", ("09:00:00", "10:00:00"))
def test_missing_timezone_never_falls_back_to_same_day_wall_clock_ordering(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    origin_timezone: str | None,
    destination_timezone: str | None,
    arrival_time: str,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date="2026-01-15",
        departure_time="10:00:00",
        arrival_date="2026-01-15",
        arrival_time=arrival_time,
        origin_timezone=origin_timezone,
        destination_timezone=destination_timezone,
    )

    model = model_type.model_validate(payload)

    assert model.arrival_time == time.fromisoformat(arrival_time)


ONE_TIMEZONE_DST_CASES = (
    pytest.param(
        {
            "departure_date": "2026-11-01",
            "departure_time": "01:30:00",
            "arrival_date": "2026-11-01",
            "arrival_time": "03:30:00",
            "origin_timezone": "America/New_York",
            "destination_timezone": None,
        },
        "departure",
        2,
        id="origin-only-ambiguous",
    ),
    pytest.param(
        {
            "departure_date": "2026-03-08",
            "departure_time": "02:30:00",
            "arrival_date": "2026-03-08",
            "arrival_time": "03:30:00",
            "origin_timezone": "America/New_York",
            "destination_timezone": None,
        },
        "departure",
        0,
        id="origin-only-nonexistent",
    ),
    pytest.param(
        {
            "departure_date": "2026-11-01",
            "departure_time": "00:30:00",
            "arrival_date": "2026-11-01",
            "arrival_time": "01:30:00",
            "origin_timezone": None,
            "destination_timezone": "America/New_York",
        },
        "arrival",
        2,
        id="destination-only-ambiguous",
    ),
    pytest.param(
        {
            "departure_date": "2026-03-08",
            "departure_time": "01:30:00",
            "arrival_date": "2026-03-08",
            "arrival_time": "02:30:00",
            "origin_timezone": None,
            "destination_timezone": "America/New_York",
        },
        "arrival",
        0,
        id="destination-only-nonexistent",
    ),
)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize(
    ("schedule", "transition_endpoint", "expected_mapping_count"),
    ONE_TIMEZONE_DST_CASES,
)
def test_one_timezone_never_resolves_gap_or_overlap_endpoint(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    schedule: dict[str, object],
    transition_endpoint: str,
    expected_mapping_count: int,
) -> None:
    del name
    endpoint_date = date.fromisoformat(
        str(schedule[f"{transition_endpoint}_date"])
    )
    endpoint_time = time.fromisoformat(
        str(schedule[f"{transition_endpoint}_time"])
    )
    assert (
        _independent_local_mapping_count(
            endpoint_date,
            endpoint_time,
            "America/New_York",
        )
        == expected_mapping_count
    )
    assert (schedule["origin_timezone"] is None) != (
        schedule["destination_timezone"] is None
    )

    payload = payload_factory()
    payload.update(schedule)

    model = model_type.model_validate(payload)

    assert getattr(model, f"{transition_endpoint}_time") == endpoint_time


ABSOLUTE_CHRONOLOGY_CASES = (
    pytest.param(
        {
            "departure_date": "2026-01-15",
            "departure_time": "10:00:00",
            "origin_timezone": "Asia/Shanghai",
            "arrival_date": "2026-01-15",
            "arrival_time": "09:00:00",
            "destination_timezone": "Europe/London",
        },
        True,
        None,
        id="clock-earlier-instant-later",
    ),
    pytest.param(
        {
            "departure_date": "2026-01-15",
            "departure_time": "10:00:00",
            "origin_timezone": "Europe/London",
            "arrival_date": "2026-01-15",
            "arrival_time": "17:00:00",
            "destination_timezone": "Asia/Shanghai",
        },
        False,
        "arrival instant must be later",
        id="clock-later-instant-earlier",
    ),
    pytest.param(
        {
            "departure_date": "2026-01-15",
            "departure_time": "10:00:00",
            "origin_timezone": "Europe/London",
            "arrival_date": "2026-01-15",
            "arrival_time": "18:00:00",
            "destination_timezone": "Asia/Shanghai",
        },
        False,
        "arrival instant must be later",
        id="equal-instant",
    ),
    pytest.param(
        {
            "departure_date": "2026-01-15",
            "departure_time": "23:30:00",
            "origin_timezone": "Europe/London",
            "arrival_date": "2026-01-16",
            "arrival_time": "01:00:00",
            "destination_timezone": "Europe/London",
        },
        True,
        None,
        id="overnight-next-day",
    ),
    pytest.param(
        {
            "departure_date": "2026-01-15",
            "departure_time": "10:00:00",
            "origin_timezone": "Europe/London",
            "arrival_date": "2026-01-17",
            "arrival_time": "09:00:00",
            "destination_timezone": "Europe/London",
        },
        True,
        None,
        id="multi-day",
    ),
)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize(
    ("schedule", "accepted", "error_fragment"),
    ABSOLUTE_CHRONOLOGY_CASES,
)
def test_both_timezones_use_strict_absolute_instant_chronology(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    schedule: dict[str, object],
    accepted: bool,
    error_fragment: str | None,
) -> None:
    del name
    payload = payload_factory()
    payload.update(schedule)

    if accepted:
        model_type.model_validate(payload)
        return

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)
    _assert_error(
        exc_info,
        (),
        message_fragment=error_fragment,
        only_error=True,
    )


BOUNDARY_UNIQUE_CHRONOLOGY_CASES = (
    pytest.param(
        {
            "departure_date": "0001-01-01",
            "departure_time": "00:00:00",
            "arrival_date": "0001-01-01",
            "arrival_time": "01:00:00",
            "origin_timezone": "Asia/Shanghai",
            "destination_timezone": "Asia/Shanghai",
        },
        date(1, 1, 1),
        id="year-1-utc-underflow-boundary",
    ),
    pytest.param(
        {
            "departure_date": "9999-12-31",
            "departure_time": "22:00:00",
            "arrival_date": "9999-12-31",
            "arrival_time": "23:00:00",
            "origin_timezone": "America/New_York",
            "destination_timezone": "America/New_York",
        },
        date(9999, 12, 31),
        id="year-9999-utc-overflow-boundary",
    ),
)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize(
    ("schedule", "expected_date"),
    BOUNDARY_UNIQUE_CHRONOLOGY_CASES,
)
def test_transport_unique_instants_cover_full_local_date_domain_without_overflow(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    schedule: dict[str, object],
    expected_date: date,
) -> None:
    del name
    payload = payload_factory()
    payload.update(schedule)

    model = model_type.model_validate(payload)

    assert model.departure_date == expected_date
    assert model.arrival_date == expected_date


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
def test_fixed_unique_dst_local_times_resolve_and_compare(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date="2026-03-08",
        departure_time="03:30:00",
        arrival_date="2026-03-08",
        arrival_time="04:30:00",
        origin_timezone="America/New_York",
        destination_timezone="America/New_York",
    )

    model = model_type.model_validate(payload)

    assert model.departure_time == time(3, 30)
    assert model.arrival_time == time(4, 30)


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize("endpoint", ("departure", "arrival"))
def test_unique_wall_clock_with_direct_python_fold_one_remains_unique(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    endpoint: str,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date=date(2026, 3, 8),
        departure_time=time(3, 30),
        arrival_date=date(2026, 3, 8),
        arrival_time=time(4, 30),
        origin_timezone="America/New_York",
        destination_timezone="America/New_York",
    )
    payload[f"{endpoint}_time"] = (
        time(3, 30, fold=1) if endpoint == "departure" else time(4, 30, fold=1)
    )
    endpoint_time = payload[f"{endpoint}_time"]
    assert isinstance(endpoint_time, time)
    assert (
        _independent_local_mapping_count(
            date(2026, 3, 8),
            endpoint_time,
            "America/New_York",
        )
        == 1
    )

    model = model_type.model_validate(payload)

    assert model.model_dump(mode="json")[f"{endpoint}_time"] in {
        "03:30:00",
        "04:30:00",
    }


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize("endpoint", ("departure", "arrival"))
def test_nonexistent_dst_local_time_is_rejected_at_either_endpoint(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    endpoint: str,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date="2026-03-08",
        departure_time="01:30:00",
        arrival_date="2026-03-08",
        arrival_time="03:30:00",
        origin_timezone="America/New_York",
        destination_timezone="America/New_York",
    )
    payload[f"{endpoint}_time"] = "02:30:00"

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="nonexistent",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize("endpoint", ("departure", "arrival"))
def test_ambiguous_dst_local_time_is_rejected_at_either_endpoint(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    endpoint: str,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date="2026-11-01",
        departure_time="00:30:00",
        arrival_date="2026-11-01",
        arrival_time="03:30:00",
        origin_timezone="America/New_York",
        destination_timezone="America/New_York",
    )
    payload[f"{endpoint}_time"] = "01:30:00"

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="ambiguous",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("name", "model_type", "payload_factory"),
    TRANSPORT_CASES,
    ids=[case[0] for case in TRANSPORT_CASES],
)
@pytest.mark.parametrize("endpoint", ("departure", "arrival"))
@pytest.mark.parametrize("fold", (0, 1))
def test_direct_python_time_fold_never_disambiguates_an_overlap(
    name: str,
    model_type: DetailsModel,
    payload_factory: PayloadFactory,
    endpoint: str,
    fold: int,
) -> None:
    del name
    payload = payload_factory()
    payload.update(
        departure_date=date(2026, 11, 1),
        departure_time=time(0, 30),
        arrival_date=date(2026, 11, 1),
        arrival_time=time(3, 30),
        origin_timezone="America/New_York",
        destination_timezone="America/New_York",
    )
    payload[f"{endpoint}_time"] = time(1, 30, fold=fold)

    with pytest.raises(ValidationError) as exc_info:
        model_type.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="ambiguous",
        only_error=True,
    )


@pytest.mark.parametrize(
    ("local_date", "local_time", "expected_mapping_count", "error_fragment"),
    (
        pytest.param(
            date(2026, 10, 4),
            time(2, 15),
            0,
            "nonexistent",
            id="thirty-minute-gap",
        ),
        pytest.param(
            date(2026, 4, 5),
            time(1, 45),
            2,
            "ambiguous",
            id="thirty-minute-overlap",
        ),
    ),
)
def test_lord_howe_non_hour_transition_is_rejected_by_mapping_semantics(
    local_date: date,
    local_time: time,
    expected_mapping_count: int,
    error_fragment: str,
) -> None:
    assert (
        _independent_local_mapping_count(
            local_date,
            local_time,
            "Australia/Lord_Howe",
        )
        == expected_mapping_count
    )
    payload = _valid_flight_payload()
    payload.update(
        departure_date=local_date,
        departure_time=local_time,
        arrival_date=local_date,
        arrival_time=time(3, 30),
        origin_timezone="Australia/Lord_Howe",
        destination_timezone="Australia/Lord_Howe",
    )

    with pytest.raises(ValidationError) as exc_info:
        FlightDetails.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment=error_fragment,
        only_error=True,
    )


LODGING_CHRONOLOGY_CASES = (
    pytest.param(
        "2026-01-15",
        "10:00:00",
        "2026-01-15",
        "11:00:00",
        True,
        None,
        id="same-day-later",
    ),
    pytest.param(
        "2026-01-15",
        "10:00:00",
        "2026-01-15",
        "10:00:00",
        False,
        "same-day check_out_time must be later",
        id="same-day-equal",
    ),
    pytest.param(
        "2026-01-15",
        "10:00:00",
        "2026-01-15",
        "09:59:00",
        False,
        "same-day check_out_time must be later",
        id="same-day-earlier",
    ),
    pytest.param(
        "2026-01-15",
        "10:00:00",
        "2026-01-16",
        "10:00:00",
        True,
        None,
        id="next-day-same-clock",
    ),
    pytest.param(
        "2026-01-15",
        "18:00:00",
        "2026-01-16",
        "08:00:00",
        True,
        None,
        id="next-day-earlier-clock",
    ),
    pytest.param(
        "2026-01-15",
        "10:00:00",
        "2026-01-14",
        "11:00:00",
        False,
        "check_out_date must not be earlier",
        id="checkout-date-earlier",
    ),
)


@pytest.mark.parametrize(
    (
        "check_in_date",
        "check_in_time",
        "check_out_date",
        "check_out_time",
        "accepted",
        "error_fragment",
    ),
    LODGING_CHRONOLOGY_CASES,
)
def test_lodging_uses_only_frozen_local_wall_clock_chronology(
    check_in_date: str,
    check_in_time: str,
    check_out_date: str,
    check_out_time: str,
    accepted: bool,
    error_fragment: str | None,
) -> None:
    payload = _valid_lodging_payload()
    payload.update(
        check_in_date=check_in_date,
        check_in_time=check_in_time,
        check_out_date=check_out_date,
        check_out_time=check_out_time,
    )

    if accepted:
        LodgingDetails.model_validate(payload)
        return

    with pytest.raises(ValidationError) as exc_info:
        LodgingDetails.model_validate(payload)
    _assert_error(
        exc_info,
        (),
        message_fragment=error_fragment,
        only_error=True,
    )


def test_lodging_composes_committed_local_date_and_time_primitives() -> None:
    payload = _valid_lodging_payload()
    payload.update(
        check_in_date=date(2026, 1, 15),
        check_in_time=time(15, 0, 5),
        check_out_date=date(2026, 1, 16),
        check_out_time=time(8, 30, 5),
    )

    model = LodgingDetails.model_validate(payload)
    canonical_dump = model.model_dump(mode="json")

    assert model.check_in_date == date(2026, 1, 15)
    assert model.check_in_time == time(15, 0, 5)
    assert canonical_dump["check_in_date"] == "2026-01-15"
    assert canonical_dump["check_in_time"] == "15:00:05"


@pytest.mark.parametrize(
    ("field_name", "invalid_value"),
    (
        ("check_in_date", "2026-1-15"),
        ("check_out_date", "2026-02-30"),
        ("check_in_time", "15:00"),
        ("check_out_time", "16:00:00.1"),
    ),
)
def test_lodging_keeps_05a_local_date_and_time_lexical_boundaries(
    field_name: str,
    invalid_value: object,
) -> None:
    payload = _valid_lodging_payload()
    payload[field_name] = invalid_value

    with pytest.raises(ValidationError) as exc_info:
        LodgingDetails.model_validate(payload)

    _assert_error(exc_info, (field_name,), only_error=True)


def test_canonical_json_contains_no_schema_version_or_common_truth() -> None:
    forbidden_fields = {
        "category",
        "subtype",
        "title",
        "notes",
        "price_amount",
        "currency",
        "primary_place_id",
        "origin_place_id",
        "destination_place_id",
        "schema_version",
        "details_schema_version",
        "version",
        "create_fingerprint",
        "create_fingerprint_version",
        "created_at",
        "updated_at",
        "time_mode",
    }

    for _, model_type, _, full_payload_factory, _, _ in DETAIL_CASES:
        canonical_dump = model_type.model_validate(
            full_payload_factory()
        ).model_dump(mode="json")
        assert canonical_dump.keys().isdisjoint(forbidden_fields)
