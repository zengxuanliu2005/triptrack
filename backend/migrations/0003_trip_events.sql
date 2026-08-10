CREATE TABLE trip_events (
    id TEXT NOT NULL PRIMARY KEY
        CHECK (typeof(id) = 'text' AND length(trim(id)) > 0),
    trip_id TEXT NOT NULL,
    category TEXT NOT NULL
        CHECK (
            typeof(category) = 'text'
            AND category IN (
                'transport',
                'lodging',
                'activity',
                'dining',
                'other'
            )
        ),
    subtype TEXT NOT NULL
        CHECK (
            typeof(subtype) = 'text'
            AND subtype IN (
                'flight',
                'train',
                'ferry',
                'lodging',
                'attraction',
                'check_in_spot',
                'experience',
                'breakfast',
                'lunch',
                'dinner',
                'cafe',
                'other_dining',
                'other'
            )
        ),
    title TEXT NOT NULL
        CHECK (typeof(title) = 'text' AND length(trim(title)) > 0),
    notes TEXT,
    price_amount TEXT,
    currency TEXT,
    primary_place_id TEXT,
    origin_place_id TEXT,
    destination_place_id TEXT,
    details_json TEXT NOT NULL
        CHECK (
            typeof(details_json) = 'text'
            AND CASE
                WHEN json_valid(details_json)
                    THEN json_type(details_json) = 'object'
                ELSE 0
            END
        )
        CHECK (
            CASE
                WHEN json_valid(details_json)
                    THEN typeof(json_extract(details_json, '$.kind')) = 'text'
                        AND json_extract(details_json, '$.kind') = subtype
                ELSE 0
            END
        ),
    details_schema_version INTEGER NOT NULL DEFAULT 1
        CHECK (
            typeof(details_schema_version) = 'integer'
            AND details_schema_version >= 1
        ),
    version INTEGER NOT NULL DEFAULT 1
        CHECK (typeof(version) = 'integer' AND version >= 1),
    create_fingerprint TEXT NOT NULL COLLATE BINARY
        CHECK (
            typeof(create_fingerprint) = 'text'
            AND length(create_fingerprint) = 64
            AND create_fingerprint NOT GLOB '*[^0-9a-f]*'
        ),
    create_fingerprint_version INTEGER NOT NULL
        CHECK (
            typeof(create_fingerprint_version) = 'integer'
            AND create_fingerprint_version >= 1
        ),
    created_at TEXT NOT NULL
        DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
        CHECK (
            datetime(created_at) IS NOT NULL
            AND strftime(
                '%Y-%m-%dT%H:%M:%fZ',
                created_at
            ) = created_at
            AND substr(created_at, 1, 4) BETWEEN '0001' AND '9999'
            AND (
                substr(created_at, 12, 2) GLOB '[0-1][0-9]'
                OR substr(created_at, 12, 2) GLOB '2[0-3]'
            )
            AND substr(created_at, -1, 1) = 'Z'
        ),
    updated_at TEXT NOT NULL
        DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
        CHECK (
            datetime(updated_at) IS NOT NULL
            AND strftime(
                '%Y-%m-%dT%H:%M:%fZ',
                updated_at
            ) = updated_at
            AND substr(updated_at, 1, 4) BETWEEN '0001' AND '9999'
            AND (
                substr(updated_at, 12, 2) GLOB '[0-1][0-9]'
                OR substr(updated_at, 12, 2) GLOB '2[0-3]'
            )
            AND substr(updated_at, -1, 1) = 'Z'
        ),
    FOREIGN KEY (trip_id) REFERENCES trips(id) ON DELETE CASCADE,
    FOREIGN KEY (primary_place_id) REFERENCES places(id) ON DELETE RESTRICT,
    FOREIGN KEY (origin_place_id) REFERENCES places(id) ON DELETE RESTRICT,
    FOREIGN KEY (destination_place_id) REFERENCES places(id) ON DELETE RESTRICT,
    CHECK (
        (category = 'transport' AND subtype IN ('flight', 'train', 'ferry'))
        OR (category = 'lodging' AND subtype = 'lodging')
        OR (
            category = 'activity'
            AND subtype IN ('attraction', 'check_in_spot', 'experience')
        )
        OR (
            category = 'dining'
            AND subtype IN (
                'breakfast',
                'lunch',
                'dinner',
                'cafe',
                'other_dining'
            )
        )
        OR (category = 'other' AND subtype = 'other')
    ),
    CHECK (
        (price_amount IS NULL AND currency IS NULL)
        OR (
            price_amount IS NOT NULL
            AND currency IS NOT NULL
            AND typeof(price_amount) = 'text'
            AND length(price_amount) > 0
            AND price_amount NOT GLOB '*[^0-9.]*'
            AND length(price_amount) - length(replace(price_amount, '.', '')) <= 1
            AND substr(price_amount, 1, 1) != '.'
            AND substr(price_amount, -1, 1) != '.'
            AND typeof(currency) = 'text'
            AND length(trim(currency)) > 0
        )
    ),
    CHECK (created_at <= updated_at)
);

CREATE INDEX index_trip_events_trip_id
    ON trip_events (trip_id);

CREATE INDEX index_trip_events_primary_place_id
    ON trip_events (primary_place_id);

CREATE INDEX index_trip_events_origin_place_id
    ON trip_events (origin_place_id);

CREATE INDEX index_trip_events_destination_place_id
    ON trip_events (destination_place_id);
