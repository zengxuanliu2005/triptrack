from __future__ import annotations

import json
from datetime import UTC, date, datetime, time, timedelta, timezone
from decimal import Decimal
from uuid import UUID
from zoneinfo import ZoneInfo

import pytest
from pydantic import ValidationError

from app.models.core import ApiModel
from app.models.events import (
    CommonEventCreate,
    CommonEventPersisted,
    CommonEventUpdate,
    EventCategory,
    EventSubtype,
    IanaTimezone,
    LocalDate,
    LocalTime,
)

EVENT_ID = "550E8400-E29B-41D4-A716-446655440000"
TRIP_ID = "6BA7B810-9DAD-41D1-80B4-00C04FD430C8"
PRIMARY_PLACE_ID = "123E4567-E89B-42D3-A456-426614174000"
ORIGIN_PLACE_ID = "123E4567-E89B-42D3-A456-426614174001"
DESTINATION_PLACE_ID = "123E4567-E89B-42D3-A456-426614174002"
VALID_FINGERPRINT = "0123456789abcdef" * 4

EXPECTED_CATEGORY_SUBTYPE_MATRIX = {
    "transport": ("flight", "train", "ferry"),
    "lodging": ("lodging",),
    "activity": ("attraction", "check_in_spot", "experience"),
    "dining": ("breakfast", "lunch", "dinner", "cafe", "other_dining"),
    "other": ("other",),
}
EXPECTED_CATEGORIES = (
    "transport",
    "lodging",
    "activity",
    "dining",
    "other",
)
EXPECTED_SUBTYPES = (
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
EXPECTED_VALID_PAIRS = tuple(
    (category, subtype)
    for category, subtypes in EXPECTED_CATEGORY_SUBTYPE_MATRIX.items()
    for subtype in subtypes
)
EXPECTED_INVALID_CROSS_PAIRS = tuple(
    (category, subtype)
    for category in EXPECTED_CATEGORIES
    for subtype in EXPECTED_SUBTYPES
    if subtype not in EXPECTED_CATEGORY_SUBTYPE_MATRIX[category]
)

CREATE_FIELDS = {
    "id",
    "trip_id",
    "category",
    "subtype",
    "notes",
    "price_amount",
    "currency",
    "primary_place_id",
    "origin_place_id",
    "destination_place_id",
}
UPDATE_FIELDS = {
    "notes",
    "price_amount",
    "currency",
    "primary_place_id",
    "origin_place_id",
    "destination_place_id",
}
PERSISTED_FIELDS = {
    "id",
    "trip_id",
    "category",
    "subtype",
    "title",
    "notes",
    "price_amount",
    "currency",
    "primary_place_id",
    "origin_place_id",
    "destination_place_id",
    "details_schema_version",
    "version",
    "create_fingerprint",
    "create_fingerprint_version",
    "created_at",
    "updated_at",
}


class _LocalDateProbe(ApiModel):
    value: LocalDate


class _LocalTimeProbe(ApiModel):
    value: LocalTime


class _TimezoneProbe(ApiModel):
    value: IanaTimezone


def _valid_create_payload() -> dict[str, object]:
    return {
        "id": EVENT_ID,
        "trip_id": TRIP_ID,
        "category": "transport",
        "subtype": "flight",
    }


def _valid_update_payload() -> dict[str, object]:
    return {
        "notes": None,
        "price_amount": None,
        "currency": None,
        "primary_place_id": None,
        "origin_place_id": None,
        "destination_place_id": None,
    }


def _valid_persisted_payload() -> dict[str, object]:
    return {
        "id": EVENT_ID,
        "trip_id": TRIP_ID,
        "category": "transport",
        "subtype": "flight",
        "title": "Flight from origin to destination",
        "notes": None,
        "price_amount": None,
        "currency": None,
        "primary_place_id": None,
        "origin_place_id": None,
        "destination_place_id": None,
        "details_schema_version": 1,
        "version": 1,
        "create_fingerprint": VALID_FINGERPRINT,
        "create_fingerprint_version": 1,
        "created_at": "2026-08-11T01:02:03.000Z",
        "updated_at": "2026-08-11T01:02:04.000Z",
    }


def _payload_for(model_name: str) -> dict[str, object]:
    if model_name == "create":
        return _valid_create_payload()
    if model_name == "update":
        return _valid_update_payload()
    if model_name == "persisted":
        return _valid_persisted_payload()
    raise AssertionError(f"unknown test model name: {model_name}")


def _validate_model(model_name: str, payload: dict[str, object]) -> object:
    if model_name == "create":
        return CommonEventCreate.model_validate(payload)
    if model_name == "update":
        return CommonEventUpdate.model_validate(payload)
    if model_name == "persisted":
        return CommonEventPersisted.model_validate(payload)
    raise AssertionError(f"unknown test model name: {model_name}")


def _assert_error(
    exc_info: pytest.ExceptionInfo[ValidationError],
    location: tuple[object, ...],
    *,
    message_fragment: str | None = None,
    error_type: str | None = None,
) -> None:
    matches = [
        error
        for error in exc_info.value.errors(include_url=False)
        if tuple(error["loc"]) == location
    ]
    assert matches, exc_info.value.errors(include_url=False)
    if message_fragment is not None:
        assert any(message_fragment in str(error["msg"]) for error in matches)
    if error_type is not None:
        assert any(error["type"] == error_type for error in matches)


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
                if not isinstance(target, dict):
                    raise AssertionError(f"invalid local schema reference: {reference}")
                target = target[
                    component.replace("~1", "/").replace("~0", "~")
                ]
            collect(target)

        schema_type = schema.get("type")
        if isinstance(schema_type, str):
            types.add(schema_type)
        elif isinstance(schema_type, list):
            types.update(
                item for item in schema_type if isinstance(item, str)
            )

        for branch_name in ("anyOf", "oneOf", "allOf"):
            branches = schema.get(branch_name)
            if isinstance(branches, list):
                for branch in branches:
                    collect(branch)

    collect(field_schema)
    return types


def test_event_category_and_subtype_domains_are_exact() -> None:
    assert tuple(member.value for member in EventCategory) == EXPECTED_CATEGORIES
    assert tuple(member.value for member in EventSubtype) == EXPECTED_SUBTYPES
    assert len(EXPECTED_VALID_PAIRS) == 13
    assert len(EXPECTED_INVALID_CROSS_PAIRS) == 52


@pytest.mark.parametrize(("category", "subtype"), EXPECTED_VALID_PAIRS)
def test_every_frozen_category_subtype_pair_is_accepted(
    category: str,
    subtype: str,
) -> None:
    payload = _valid_create_payload()
    payload.update(category=category, subtype=subtype)

    model = CommonEventCreate.model_validate(payload)

    assert model.category.value == category
    assert model.subtype.value == subtype


@pytest.mark.parametrize(("category", "subtype"), EXPECTED_INVALID_CROSS_PAIRS)
def test_every_cross_category_subtype_pair_is_rejected(
    category: str,
    subtype: str,
) -> None:
    payload = _valid_create_payload()
    payload.update(category=category, subtype=subtype)

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="subtype is not valid for category",
    )


@pytest.mark.parametrize(("category", "subtype"), EXPECTED_VALID_PAIRS)
def test_persisted_accepts_every_frozen_category_subtype_pair(
    category: str,
    subtype: str,
) -> None:
    payload = _valid_persisted_payload()
    payload.update(category=category, subtype=subtype)

    model = CommonEventPersisted.model_validate(payload)

    assert model.category.value == category
    assert model.subtype.value == subtype


@pytest.mark.parametrize(
    ("category", "subtype"),
    EXPECTED_INVALID_CROSS_PAIRS,
)
def test_persisted_rejects_every_cross_category_subtype_pair(
    category: str,
    subtype: str,
) -> None:
    payload = _valid_persisted_payload()
    payload.update(category=category, subtype=subtype)

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="subtype is not valid for category",
    )


@pytest.mark.parametrize(
    "invalid_category",
    (
        "unknown",
        "Transport",
        "TRANSPORT",
        " transport",
        "transport ",
        "",
        1,
        1.0,
        True,
        b"transport",
        ["transport"],
    ),
)
def test_category_tokens_are_not_coerced_or_normalized(
    invalid_category: object,
) -> None:
    payload = _valid_create_payload()
    payload["category"] = invalid_category

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, ("category",))


@pytest.mark.parametrize(
    "invalid_subtype",
    (
        "unknown",
        "Flight",
        "FLIGHT",
        " flight",
        "flight ",
        "",
        1,
        1.0,
        True,
        b"flight",
        ["flight"],
    ),
)
def test_subtype_tokens_are_not_coerced_or_normalized(
    invalid_subtype: object,
) -> None:
    payload = _valid_create_payload()
    payload["subtype"] = invalid_subtype

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, ("subtype",))


def test_minimal_common_create_has_exact_fields_and_defaults() -> None:
    model = CommonEventCreate.model_validate(_valid_create_payload())

    assert set(model.model_dump()) == CREATE_FIELDS
    assert model.id == UUID(EVENT_ID)
    assert model.trip_id == UUID(TRIP_ID)
    assert model.category is EventCategory.TRANSPORT
    assert model.subtype is EventSubtype.FLIGHT
    assert model.notes is None
    assert model.price_amount is None
    assert model.currency is None
    assert model.primary_place_id is None
    assert model.origin_place_id is None
    assert model.destination_place_id is None


@pytest.mark.parametrize("missing_field", ("id", "trip_id", "category", "subtype"))
def test_common_create_requires_exact_identity_fields(
    missing_field: str,
) -> None:
    payload = _valid_create_payload()
    del payload[missing_field]

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, (missing_field,), error_type="missing")


def test_common_create_optional_fields_accept_explicit_null() -> None:
    payload = _valid_create_payload()
    payload.update(
        notes=None,
        price_amount=None,
        currency=None,
        primary_place_id=None,
        origin_place_id=None,
        destination_place_id=None,
    )

    model = CommonEventCreate.model_validate(payload)

    assert all(
        getattr(model, field_name) is None
        for field_name in (
            "notes",
            "price_amount",
            "currency",
            "primary_place_id",
            "origin_place_id",
            "destination_place_id",
        )
    )


@pytest.mark.parametrize(
    ("forbidden_field", "value"),
    (
        ("title", "Client title"),
        ("details", {"kind": "flight"}),
        ("details_json", '{"kind":"flight"}'),
        ("details_schema_version", 1),
        ("version", 1),
        ("expected_version", 1),
        ("create_fingerprint", VALID_FINGERPRINT),
        ("create_fingerprint_version", 1),
        ("created_at", "2026-08-11T01:02:03.000Z"),
        ("updated_at", "2026-08-11T01:02:03.000Z"),
        ("time_mode", "fixed"),
        ("flight_number", "MU1234"),
        ("provider_raw", {"name": "untrusted"}),
        ("projection_targets", []),
        ("unexpected_field", "typo"),
    ),
)
def test_common_create_rejects_service_owned_and_unknown_fields(
    forbidden_field: str,
    value: object,
) -> None:
    payload = _valid_create_payload()
    payload[forbidden_field] = value

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(
        exc_info,
        (forbidden_field,),
        error_type="extra_forbidden",
    )


def test_notes_are_preserved_without_normalization_or_length_limit() -> None:
    notes = "  Mixed CASE notes \n" + ("x" * 10_000)
    create_payload = _valid_create_payload()
    create_payload["notes"] = notes
    update_payload = _valid_update_payload()
    update_payload["notes"] = notes
    persisted_payload = _valid_persisted_payload()
    persisted_payload["notes"] = notes

    assert CommonEventCreate.model_validate(create_payload).notes == notes
    assert CommonEventUpdate.model_validate(update_payload).notes == notes
    assert CommonEventPersisted.model_validate(persisted_payload).notes == notes


def test_blank_notes_are_not_converted_to_null() -> None:
    payload = _valid_create_payload()
    payload["notes"] = ""

    model = CommonEventCreate.model_validate(payload)

    assert model.notes == ""


def test_common_update_is_exact_full_replacement_state() -> None:
    payload = {
        "notes": "Keep exact text",
        "price_amount": "12.50",
        "currency": "CNY",
        "primary_place_id": PRIMARY_PLACE_ID,
        "origin_place_id": ORIGIN_PLACE_ID,
        "destination_place_id": DESTINATION_PLACE_ID,
    }

    model = CommonEventUpdate.model_validate(payload)

    assert set(model.model_dump()) == UPDATE_FIELDS
    assert model.notes == "Keep exact text"
    assert model.price_amount == Decimal("12.50")
    assert model.currency == "CNY"


@pytest.mark.parametrize("missing_field", tuple(sorted(UPDATE_FIELDS)))
def test_common_update_rejects_omission_of_each_replacement_field(
    missing_field: str,
) -> None:
    payload = _valid_update_payload()
    del payload[missing_field]

    with pytest.raises(ValidationError) as exc_info:
        CommonEventUpdate.model_validate(payload)

    _assert_error(exc_info, (missing_field,), error_type="missing")


def test_common_update_accepts_explicit_null_for_every_field() -> None:
    model = CommonEventUpdate.model_validate(_valid_update_payload())

    assert set(model.model_dump()) == UPDATE_FIELDS
    assert all(getattr(model, field_name) is None for field_name in UPDATE_FIELDS)


@pytest.mark.parametrize(
    ("forbidden_field", "value"),
    (
        ("id", EVENT_ID),
        ("trip_id", TRIP_ID),
        ("category", "transport"),
        ("subtype", "flight"),
        ("title", "Client title"),
        ("details", {"kind": "flight"}),
        ("details_json", '{"kind":"flight"}'),
        ("details_schema_version", 1),
        ("version", 1),
        ("expected_version", 1),
        ("create_fingerprint", VALID_FINGERPRINT),
        ("create_fingerprint_version", 1),
        ("created_at", "2026-08-11T01:02:03.000Z"),
        ("updated_at", "2026-08-11T01:02:03.000Z"),
        ("time_mode", "fixed"),
        ("flight_number", "MU1234"),
        ("provider_raw", {"name": "untrusted"}),
        ("unexpected_field", "typo"),
    ),
)
def test_common_update_rejects_immutable_and_unknown_fields(
    forbidden_field: str,
    value: object,
) -> None:
    payload = _valid_update_payload()
    payload[forbidden_field] = value

    with pytest.raises(ValidationError) as exc_info:
        CommonEventUpdate.model_validate(payload)

    _assert_error(
        exc_info,
        (forbidden_field,),
        error_type="extra_forbidden",
    )


def test_common_persisted_is_exact_validated_relational_component() -> None:
    payload = _valid_persisted_payload()
    payload.update(
        notes="Persisted notes",
        price_amount="0.00",
        currency="USD",
        primary_place_id=PRIMARY_PLACE_ID,
        origin_place_id=ORIGIN_PLACE_ID,
        destination_place_id=DESTINATION_PLACE_ID,
        details_schema_version=2,
        version=3,
        create_fingerprint_version=4,
    )

    model = CommonEventPersisted.model_validate(payload)

    assert set(model.model_dump()) == PERSISTED_FIELDS
    assert model.title == "Flight from origin to destination"
    assert model.details_schema_version == 2
    assert model.version == 3
    assert model.create_fingerprint_version == 4
    assert model.price_amount == Decimal("0.00")


@pytest.mark.parametrize(
    "title",
    (
        "Canonical title",
        "Flight from origin to destination",
        "  Canonical title with internal spaces  ",
        " \t ",
    ),
)
def test_persisted_title_accepts_exact_sqlite_nonblank_semantics(
    title: str,
) -> None:
    payload = _valid_persisted_payload()
    payload["title"] = title

    model = CommonEventPersisted.model_validate(payload)

    assert model.title == title


@pytest.mark.parametrize("title", ("", " ", "   "))
def test_persisted_title_rejects_values_blank_under_sqlite_trim(
    title: str,
) -> None:
    payload = _valid_persisted_payload()
    payload["title"] = title

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(
        exc_info,
        ("title",),
        message_fragment="SQLite trim semantics",
    )


@pytest.mark.parametrize("missing_field", tuple(sorted(PERSISTED_FIELDS)))
def test_common_persisted_requires_every_relational_component_field(
    missing_field: str,
) -> None:
    payload = _valid_persisted_payload()
    del payload[missing_field]

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(exc_info, (missing_field,), error_type="missing")


def test_common_persisted_nullable_fields_are_required_but_accept_null() -> None:
    payload = _valid_persisted_payload()

    model = CommonEventPersisted.model_validate(payload)

    assert model.notes is None
    assert model.price_amount is None
    assert model.currency is None
    assert model.primary_place_id is None
    assert model.origin_place_id is None
    assert model.destination_place_id is None


@pytest.mark.parametrize(
    ("forbidden_field", "value"),
    (
        ("details", {"kind": "flight"}),
        ("details_json", '{"kind":"flight"}'),
        ("time_mode", "fixed"),
        ("unexpected_field", "typo"),
    ),
)
def test_common_persisted_rejects_non_common_columns(
    forbidden_field: str,
    value: object,
) -> None:
    payload = _valid_persisted_payload()
    payload[forbidden_field] = value

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(
        exc_info,
        (forbidden_field,),
        error_type="extra_forbidden",
    )


@pytest.mark.parametrize(
    "field_name",
    ("details_schema_version", "version", "create_fingerprint_version"),
)
@pytest.mark.parametrize("positive_value", (1, 2, 99))
def test_persisted_integer_metadata_accepts_future_positive_values(
    field_name: str,
    positive_value: int,
) -> None:
    payload = _valid_persisted_payload()
    payload[field_name] = positive_value

    model = CommonEventPersisted.model_validate(payload)

    assert getattr(model, field_name) == positive_value


@pytest.mark.parametrize(
    "field_name",
    ("details_schema_version", "version", "create_fingerprint_version"),
)
@pytest.mark.parametrize("invalid_value", (0, -1, "1", 1.0, True, False))
def test_persisted_integer_metadata_is_strict_and_positive(
    field_name: str,
    invalid_value: object,
) -> None:
    payload = _valid_persisted_payload()
    payload[field_name] = invalid_value

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(exc_info, (field_name,))


@pytest.mark.parametrize(
    "invalid_fingerprint",
    (
        "A" * 64,
        "g" * 64,
        "a" * 63,
        "a" * 65,
        ("a" * 63) + " ",
        " " + ("a" * 64),
        b"a" * 64,
        123,
        True,
    ),
)
def test_persisted_fingerprint_is_exact_lowercase_sha256_hex(
    invalid_fingerprint: object,
) -> None:
    payload = _valid_persisted_payload()
    payload["create_fingerprint"] = invalid_fingerprint

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(exc_info, ("create_fingerprint",))


@pytest.mark.parametrize(
    ("timestamp_text", "expected_microsecond"),
    (
        ("2026-08-11T12:34:56.000Z", 0),
        ("2026-08-11T12:34:56.001Z", 1_000),
        ("2026-08-11T12:34:56.999Z", 999_000),
    ),
)
def test_persisted_timestamp_json_accepts_exact_milliseconds(
    timestamp_text: str,
    expected_microsecond: int,
) -> None:
    payload = _valid_persisted_payload()
    payload.update(created_at=timestamp_text, updated_at=timestamp_text)

    model = CommonEventPersisted.model_validate_json(json.dumps(payload))
    json_payload = model.model_dump(mode="json")

    assert model.created_at.tzinfo is not None
    assert model.created_at.utcoffset() == timedelta(0)
    assert model.created_at.microsecond == expected_microsecond
    assert json_payload["created_at"] == timestamp_text
    assert json_payload["updated_at"] == timestamp_text


@pytest.mark.parametrize(
    "invalid_timestamp",
    (
        "2026-08-11T12:34:56Z",
        "2026-08-11T12:34:56.0Z",
        "2026-08-11T12:34:56.00Z",
        "2026-08-11T12:34:56.0000Z",
        "2026-08-11T12:34:56.000000Z",
        "2026-08-11T12:34:56.000+00:00",
        "2026-08-11T12:34:56+00:00",
        "2026-08-11T12:34:56.000z",
        "2026-08-11t12:34:56.000Z",
        "2026-08-11 12:34:56.000Z",
        " 2026-08-11T12:34:56.000Z",
        "2026-08-11T12:34:56.000Z ",
        "2026-08-11T12:34:56.000",
        "2026-02-29T12:34:56.000Z",
        "0000-01-01T12:34:56.000Z",
        "2026-08-11T24:00:00.000Z",
        "0",
        0,
        1.0,
        True,
        None,
    ),
)
def test_persisted_timestamp_json_rejects_noncanonical_inputs(
    invalid_timestamp: object,
) -> None:
    payload = _valid_persisted_payload()
    payload["created_at"] = invalid_timestamp

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate_json(json.dumps(payload))

    _assert_error(exc_info, ("created_at",))


@pytest.mark.parametrize(
    ("timestamp", "serialized"),
    (
        (
            datetime(2026, 8, 11, 12, 34, 56, tzinfo=UTC),
            "2026-08-11T12:34:56.000Z",
        ),
        (
            datetime(2026, 8, 11, 12, 34, 56, 1_000, tzinfo=UTC),
            "2026-08-11T12:34:56.001Z",
        ),
        (
            datetime(2026, 8, 11, 12, 34, 56, 999_000, tzinfo=UTC),
            "2026-08-11T12:34:56.999Z",
        ),
    ),
)
def test_persisted_timestamp_python_values_serialize_without_precision_loss(
    timestamp: datetime,
    serialized: str,
) -> None:
    payload = _valid_persisted_payload()
    payload.update(created_at=timestamp, updated_at=timestamp)

    model = CommonEventPersisted.model_validate(payload)

    assert model.created_at == timestamp
    assert model.model_dump(mode="json")["created_at"] == serialized


@pytest.mark.parametrize(
    "invalid_timestamp",
    (
        datetime(2026, 8, 11, 12, 34, 56),
        datetime(
            2026,
            8,
            11,
            12,
            34,
            56,
            tzinfo=timezone(timedelta(hours=8)),
        ),
        datetime(2026, 8, 11, 12, 34, 56, 1, tzinfo=UTC),
        datetime(2026, 8, 11, 12, 34, 56, 123_456, tzinfo=UTC),
        datetime(2026, 8, 11, 12, 34, 56, 999_999, tzinfo=UTC),
        b"2026-08-11T12:34:56.000Z",
        date(2026, 8, 11),
        time(12, 34, 56),
    ),
)
def test_persisted_timestamp_python_values_reject_invalid_semantics(
    invalid_timestamp: object,
) -> None:
    payload = _valid_persisted_payload()
    payload["created_at"] = invalid_timestamp

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(exc_info, ("created_at",))


@pytest.mark.parametrize(
    ("created_at", "updated_at"),
    (
        (
            "2026-08-11T01:02:03.000Z",
            "2026-08-11T01:02:03.000Z",
        ),
        (
            "2026-08-11T01:02:03.000Z",
            "2026-08-11T01:02:03.001Z",
        ),
    ),
)
def test_persisted_timestamp_equal_or_later_order_is_accepted(
    created_at: str,
    updated_at: str,
) -> None:
    payload = _valid_persisted_payload()
    payload.update(created_at=created_at, updated_at=updated_at)

    model = CommonEventPersisted.model_validate(payload)

    assert model.updated_at >= model.created_at


def test_persisted_timestamp_earlier_update_is_rejected() -> None:
    payload = _valid_persisted_payload()
    payload["created_at"] = "2026-08-11T01:02:05.000Z"
    payload["updated_at"] = "2026-08-11T01:02:04.000Z"

    with pytest.raises(ValidationError) as exc_info:
        CommonEventPersisted.model_validate(payload)

    _assert_error(
        exc_info,
        (),
        message_fragment="updated_at must not be earlier than created_at",
    )


@pytest.mark.parametrize("model_name", ("create", "update", "persisted"))
@pytest.mark.parametrize(
    ("amount", "currency"),
    (
        (None, None),
        ("0", "CNY"),
        ("0.00", "USD"),
        ("12", "JPY"),
        ("12.50", "CNY"),
        (Decimal("123.456789"), "USD"),
    ),
)
def test_price_currency_valid_pairs_apply_to_every_common_model(
    model_name: str,
    amount: str | Decimal | None,
    currency: str | None,
) -> None:
    payload = _payload_for(model_name)
    payload["price_amount"] = amount
    payload["currency"] = currency

    model = _validate_model(model_name, payload)

    expected_amount = None if amount is None else Decimal(amount)
    assert model.price_amount == expected_amount
    assert model.currency == currency


@pytest.mark.parametrize("model_name", ("create", "update", "persisted"))
@pytest.mark.parametrize(
    ("amount", "currency"),
    (("12.50", None), (None, "CNY")),
)
def test_price_currency_pair_invariant_fails_for_the_pair_itself(
    model_name: str,
    amount: str | None,
    currency: str | None,
) -> None:
    payload = _payload_for(model_name)
    payload["price_amount"] = amount
    payload["currency"] = currency

    with pytest.raises(ValidationError) as exc_info:
        _validate_model(model_name, payload)

    _assert_error(
        exc_info,
        (),
        message_fragment=(
            "price_amount and currency must both be null or both be provided"
        ),
    )


@pytest.mark.parametrize(
    "invalid_amount",
    (
        "-1",
        "+1",
        ".5",
        "1.",
        "1e2",
        "1E+2",
        "NaN",
        "Infinity",
        "-Infinity",
        " 1",
        "1 ",
        "",
        "1_000",
        "１２.５０",
        Decimal("-0.01"),
        Decimal("NaN"),
        Decimal("Infinity"),
        Decimal("-Infinity"),
        12,
        12.5,
        True,
        False,
        b"12.50",
    ),
)
def test_price_amount_rejects_invalid_lexical_and_semantic_values(
    invalid_amount: object,
) -> None:
    payload = _valid_create_payload()
    payload.update(price_amount=invalid_amount, currency="CNY")

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, ("price_amount",))


@pytest.mark.parametrize("json_amount", ("0", "0.00", "12", "12.50"))
def test_price_amount_accepts_decimal_strings_at_the_json_boundary(
    json_amount: str,
) -> None:
    payload = _valid_create_payload()
    payload.update(price_amount=json_amount, currency="CNY")

    model = CommonEventCreate.model_validate_json(json.dumps(payload))

    assert model.price_amount == Decimal(json_amount)
    assert model.model_dump(mode="json")["price_amount"] == json_amount


@pytest.mark.parametrize("json_amount", (12, 12.5, True, False))
def test_price_amount_rejects_json_numbers_and_booleans(
    json_amount: object,
) -> None:
    payload = _valid_create_payload()
    payload.update(price_amount=json_amount, currency="CNY")

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate_json(json.dumps(payload))

    _assert_error(exc_info, ("price_amount",))


@pytest.mark.parametrize(
    "model_type",
    (CommonEventCreate, CommonEventUpdate, CommonEventPersisted),
)
def test_price_amount_validation_schema_is_nullable_string_only(
    model_type: type[ApiModel],
) -> None:
    schema = model_type.model_json_schema(mode="validation")
    price_schema = schema["properties"]["price_amount"]

    assert _validation_schema_types(price_schema, schema) == {
        "string",
        "null",
    }


def test_persisted_timestamp_validation_schema_is_nonnullable_string_only() -> None:
    schema = CommonEventPersisted.model_json_schema(mode="validation")

    for field_name in ("created_at", "updated_at"):
        field_schema = schema["properties"][field_name]
        assert _validation_schema_types(field_schema, schema) == {"string"}


@pytest.mark.parametrize(
    "invalid_currency",
    (
        "cny",
        "Cny",
        "CNY ",
        " CNY",
        "CN",
        "CNYX",
        "",
        "CN1",
        "ÅBC",
        "ＣＮＹ",
        123,
        True,
        b"CNY",
    ),
)
def test_currency_requires_exact_three_ascii_uppercase_letters(
    invalid_currency: object,
) -> None:
    payload = _valid_create_payload()
    payload.update(price_amount="12.50", currency=invalid_currency)

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, ("currency",))


def test_decimal_python_and_json_serialization_never_use_binary_float() -> None:
    payload = _valid_create_payload()
    payload.update(price_amount=Decimal("12.5000"), currency="CNY")

    model = CommonEventCreate.model_validate(payload)
    json_payload = model.model_dump(mode="json")
    encoded_payload = json.loads(model.model_dump_json())

    assert model.model_dump()["price_amount"] == Decimal("12.5000")
    assert json_payload["price_amount"] == "12.5000"
    assert encoded_payload["price_amount"] == "12.5000"
    assert isinstance(json_payload["price_amount"], str)


def test_decimal_exponent_and_negative_zero_serialize_to_plain_decimal_text() -> None:
    exponent_payload = _valid_create_payload()
    exponent_payload.update(price_amount=Decimal("1E+2"), currency="USD")
    zero_payload = _valid_create_payload()
    zero_payload.update(price_amount=Decimal("-0"), currency="USD")

    exponent_model = CommonEventCreate.model_validate(exponent_payload)
    zero_model = CommonEventCreate.model_validate(zero_payload)

    assert exponent_model.model_dump(mode="json")["price_amount"] == "100"
    assert zero_model.model_dump(mode="json")["price_amount"] == "0"


@pytest.mark.parametrize(
    "uuid_input",
    (
        str(UUID(EVENT_ID)),
        str(UUID(EVENT_ID)).upper(),
        "{" + str(UUID(EVENT_ID)) + "}",
        "urn:uuid:" + str(UUID(EVENT_ID)),
        UUID(EVENT_ID).hex,
        UUID(EVENT_ID),
    ),
)
def test_event_uuid_standard_text_variants_are_canonicalized(
    uuid_input: str | UUID,
) -> None:
    payload = _valid_create_payload()
    payload["id"] = uuid_input

    model = CommonEventCreate.model_validate(payload)
    json_payload = model.model_dump(mode="json")

    assert model.id == UUID(EVENT_ID)
    assert json_payload["id"] == str(UUID(EVENT_ID))


def test_place_uuid_uses_the_same_textual_parser_and_canonical_dump() -> None:
    payload = _valid_create_payload()
    payload["primary_place_id"] = "urn:uuid:" + str(UUID(PRIMARY_PLACE_ID))

    model = CommonEventCreate.model_validate(payload)

    assert model.primary_place_id == UUID(PRIMARY_PLACE_ID)
    assert model.model_dump(mode="json")["primary_place_id"] == str(
        UUID(PRIMARY_PLACE_ID)
    )


@pytest.mark.parametrize(
    "padded_uuid",
    (
        " " + str(UUID(EVENT_ID)),
        str(UUID(EVENT_ID)) + " ",
        "\t" + str(UUID(EVENT_ID)),
        str(UUID(EVENT_ID)) + "\n",
    ),
)
def test_uuid_text_is_not_trimmed_before_parsing(padded_uuid: str) -> None:
    payload = _valid_create_payload()
    payload["id"] = padded_uuid

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, ("id",))


def test_nullable_place_uuid_fields_accept_none_in_every_common_model() -> None:
    for model_name in ("create", "update", "persisted"):
        model = _validate_model(model_name, _payload_for(model_name))
        assert model.primary_place_id is None
        assert model.origin_place_id is None
        assert model.destination_place_id is None


def test_update_and_persisted_place_ids_accept_uuid_text_and_objects() -> None:
    for model_name in ("update", "persisted"):
        payload = _payload_for(model_name)
        payload.update(
            primary_place_id=PRIMARY_PLACE_ID,
            origin_place_id=UUID(ORIGIN_PLACE_ID),
            destination_place_id=DESTINATION_PLACE_ID,
        )
        model = _validate_model(model_name, payload)
        assert model.primary_place_id == UUID(PRIMARY_PLACE_ID)
        assert model.origin_place_id == UUID(ORIGIN_PLACE_ID)
        assert model.destination_place_id == UUID(
            DESTINATION_PLACE_ID
        )


@pytest.mark.parametrize(
    "field_name",
    (
        "id",
        "trip_id",
        "primary_place_id",
        "origin_place_id",
        "destination_place_id",
    ),
)
def test_each_create_uuid_field_rejects_malformed_text(field_name: str) -> None:
    payload = _valid_create_payload()
    payload[field_name] = "not-a-uuid"

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, (field_name,))


@pytest.mark.parametrize(
    "invalid_uuid",
    (
        123,
        12.5,
        True,
        False,
        b"123e4567-e89b-42d3-a456-426614174000",
        b"1234567890abcdef",
        bytearray(b"1234567890abcdef"),
        "",
    ),
)
def test_uuid_fields_reject_wrong_python_primitive_types(
    invalid_uuid: object,
) -> None:
    payload = _valid_create_payload()
    payload["id"] = invalid_uuid

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate(payload)

    _assert_error(exc_info, ("id",))


@pytest.mark.parametrize("json_uuid", (123, 12.5, True, False))
def test_uuid_fields_reject_json_numbers_and_booleans(json_uuid: object) -> None:
    payload = _valid_create_payload()
    payload["id"] = json_uuid

    with pytest.raises(ValidationError) as exc_info:
        CommonEventCreate.model_validate_json(json.dumps(payload))

    _assert_error(exc_info, ("id",))


def test_local_date_accepts_canonical_json_and_python_date() -> None:
    from_json = _LocalDateProbe.model_validate_json('{"value":"2026-08-11"}')
    from_python = _LocalDateProbe.model_validate({"value": date(2026, 8, 11)})

    assert from_json.value == date(2026, 8, 11)
    assert from_python.value == date(2026, 8, 11)
    assert from_json.model_dump(mode="json") == {"value": "2026-08-11"}


@pytest.mark.parametrize(
    "invalid_date",
    (
        "2026-02-30",
        "2026-8-11",
        "20260811",
        "11/08/2026",
        "2026-08-11T00:00:00",
        " 2026-08-11",
        "2026-08-11 ",
        "",
    ),
)
def test_local_date_rejects_invalid_or_noncanonical_strings(
    invalid_date: str,
) -> None:
    with pytest.raises(ValidationError) as exc_info:
        _LocalDateProbe.model_validate({"value": invalid_date})

    _assert_error(exc_info, ("value",))


@pytest.mark.parametrize(
    "invalid_date",
    (
        datetime(2026, 8, 11, 0, 0),
        datetime(2026, 8, 11, 0, 0, tzinfo=UTC),
        time(8, 30),
        20260811,
        2026.0811,
        True,
        b"2026-08-11",
        None,
    ),
)
def test_local_date_rejects_datetime_substitution_and_wrong_types(
    invalid_date: object,
) -> None:
    with pytest.raises(ValidationError) as exc_info:
        _LocalDateProbe.model_validate({"value": invalid_date})

    _assert_error(exc_info, ("value",))


@pytest.mark.parametrize(
    ("text", "expected"),
    (
        ("00:00:00", time(0, 0, 0)),
        ("08:30:00", time(8, 30, 0)),
        ("12:34:56", time(12, 34, 56)),
        ("23:59:59", time(23, 59, 59)),
    ),
)
def test_local_time_accepts_exact_second_precision_json(
    text: str,
    expected: time,
) -> None:
    model = _LocalTimeProbe.model_validate_json(json.dumps({"value": text}))

    assert model.value == expected
    assert model.value.tzinfo is None
    assert model.value.microsecond == 0


@pytest.mark.parametrize(
    "invalid_time",
    (
        "08:30",
        "8:30:00",
        "08:30:0",
        "08:30:00.0",
        "08:30:00.1",
        "08:30:00.123",
        "08:30:00.000000",
        "08:30:00Z",
        "08:30:00+08:00",
        "08:30:00-07:00",
        " 08:30:00",
        "08:30:00 ",
        "",
        "24:00:00",
        "12:60:00",
        "12:00:60",
    ),
)
def test_local_time_rejects_every_noncanonical_json_form(
    invalid_time: str,
) -> None:
    with pytest.raises(ValidationError) as exc_info:
        _LocalTimeProbe.model_validate_json(
            json.dumps({"value": invalid_time})
        )

    _assert_error(exc_info, ("value",))


def test_local_time_accepts_naive_python_time_with_zero_microseconds() -> None:
    model = _LocalTimeProbe.model_validate({"value": time(8, 30, 5)})

    assert model.value == time(8, 30, 5)


@pytest.mark.parametrize(
    "invalid_time",
    (
        time(8, 30, 0, 1),
        time(8, 30, tzinfo=UTC),
        datetime(2026, 8, 11, 8, 30),
        timedelta(hours=8, minutes=30),
        83000,
        8.5,
        True,
        b"08:30:00",
        None,
    ),
)
def test_local_time_rejects_nonzero_microseconds_timezone_and_wrong_types(
    invalid_time: object,
) -> None:
    with pytest.raises(ValidationError) as exc_info:
        _LocalTimeProbe.model_validate({"value": invalid_time})

    _assert_error(exc_info, ("value",))


@pytest.mark.parametrize(
    ("value", "serialized"),
    (
        (time(8, 30, 0), "08:30:00"),
        (time(8, 30, 5), "08:30:05"),
    ),
)
def test_local_time_json_serialization_always_includes_seconds(
    value: time,
    serialized: str,
) -> None:
    model = _LocalTimeProbe.model_validate({"value": value})

    assert model.model_dump(mode="json") == {"value": serialized}
    assert json.loads(model.model_dump_json()) == {"value": serialized}


@pytest.mark.parametrize(
    "timezone_name",
    ("UTC", "Asia/Shanghai", "America/Los_Angeles"),
)
def test_iana_timezone_accepts_valid_names_and_preserves_strings(
    timezone_name: str,
) -> None:
    model = _TimezoneProbe.model_validate({"value": timezone_name})

    assert model.value == timezone_name
    assert model.model_dump(mode="json") == {"value": timezone_name}


@pytest.mark.parametrize(
    "invalid_timezone",
    (
        "Mars/Olympus",
        "",
        " Asia/Shanghai",
        "Asia/Shanghai ",
        "+08:00",
        "-07:00",
        8,
        8.0,
        True,
        b"UTC",
        ZoneInfo("UTC"),
        None,
    ),
)
def test_iana_timezone_rejects_invalid_fixed_offset_and_wrong_types(
    invalid_timezone: object,
) -> None:
    with pytest.raises(ValidationError) as exc_info:
        _TimezoneProbe.model_validate({"value": invalid_timezone})

    _assert_error(exc_info, ("value",))


@pytest.mark.parametrize(
    ("model_name", "field_name", "value"),
    (
        ("create", "flight_number", "MU1234"),
        ("create", "departure_date", "2026-08-11"),
        ("create", "reservation_status", "confirmed"),
        ("update", "arrival_time", "08:30:00"),
        ("update", "booking_reference", "ABC123"),
        ("persisted", "provider_raw", {"secret": "value"}),
    ),
)
def test_subtype_specific_and_provider_fields_stay_outside_05a(
    model_name: str,
    field_name: str,
    value: object,
) -> None:
    payload = _payload_for(model_name)
    payload[field_name] = value

    with pytest.raises(ValidationError) as exc_info:
        _validate_model(model_name, payload)

    _assert_error(exc_info, (field_name,), error_type="extra_forbidden")


@pytest.mark.parametrize("model_name", ("create", "update", "persisted"))
@pytest.mark.parametrize(
    ("field_name", "value"),
    (
        ("details", {"kind": "flight"}),
        ("details_json", '{"kind":"flight"}'),
        ("time_mode", "fixed"),
    ),
)
def test_every_common_dto_enforces_no_details_and_no_time_mode(
    model_name: str,
    field_name: str,
    value: object,
) -> None:
    payload = _payload_for(model_name)
    payload[field_name] = value

    with pytest.raises(ValidationError) as exc_info:
        _validate_model(model_name, payload)

    _assert_error(exc_info, (field_name,), error_type="extra_forbidden")
