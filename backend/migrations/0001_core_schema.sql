CREATE TABLE trips (
    id TEXT PRIMARY KEY
        CHECK (length(trim(id)) > 0),
    name TEXT NOT NULL
        CHECK (length(trim(name)) > 0),
    summary TEXT,
    start_date TEXT NOT NULL
        CHECK (
            date(start_date) IS NOT NULL
            AND date(start_date, '+0 days') = start_date
            AND length(start_date) = 10
            AND substr(start_date, 1, 4) BETWEEN '0001' AND '9999'
        ),
    end_date TEXT NOT NULL
        CHECK (
            date(end_date) IS NOT NULL
            AND date(end_date, '+0 days') = end_date
            AND length(end_date) = 10
            AND substr(end_date, 1, 4) BETWEEN '0001' AND '9999'
        ),
    timezone TEXT NOT NULL
        CHECK (length(trim(timezone)) > 0),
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
    CHECK (start_date <= end_date),
    CHECK (created_at <= updated_at)
);

CREATE TABLE days (
    id TEXT PRIMARY KEY
        CHECK (length(trim(id)) > 0),
    trip_id TEXT NOT NULL,
    date TEXT NOT NULL
        CHECK (
            date(date) IS NOT NULL
            AND date(date, '+0 days') = date
            AND length(date) = 10
            AND substr(date, 1, 4) BETWEEN '0001' AND '9999'
        ),
    title TEXT NOT NULL
        CHECK (length(trim(title)) > 0),
    summary TEXT,
    position INTEGER NOT NULL
        CHECK (typeof(position) = 'integer' AND position >= 0),
    order_version INTEGER NOT NULL DEFAULT 0
        CHECK (typeof(order_version) = 'integer' AND order_version >= 0),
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
    UNIQUE (trip_id, date),
    UNIQUE (trip_id, position),
    CHECK (created_at <= updated_at)
);

CREATE TABLE places (
    id TEXT PRIMARY KEY
        CHECK (length(trim(id)) > 0),
    name TEXT NOT NULL
        CHECK (length(trim(name)) > 0),
    type TEXT NOT NULL
        CHECK (length(trim(type)) > 0),
    address TEXT,
    longitude REAL,
    latitude REAL,
    amap_poi_id TEXT,
    navigation_note TEXT,
    description TEXT,
    needs_location_review INTEGER NOT NULL DEFAULT 1
        CHECK (
            typeof(needs_location_review) = 'integer'
            AND needs_location_review IN (0, 1)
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
    CHECK (
        (longitude IS NULL AND latitude IS NULL)
        OR (
            longitude IS NOT NULL
            AND latitude IS NOT NULL
            AND typeof(longitude) IN ('integer', 'real')
            AND typeof(latitude) IN ('integer', 'real')
            AND longitude BETWEEN -180.0 AND 180.0
            AND latitude BETWEEN -90.0 AND 90.0
        )
    ),
    CHECK (created_at <= updated_at)
);

CREATE TABLE itinerary_items (
    id TEXT PRIMARY KEY
        CHECK (length(trim(id)) > 0),
    day_id TEXT NOT NULL,
    place_id TEXT,
    title TEXT NOT NULL
        CHECK (length(trim(title)) > 0),
    item_type TEXT NOT NULL
        CHECK (length(trim(item_type)) > 0),
    position INTEGER NOT NULL
        CHECK (typeof(position) = 'integer' AND position >= 0),
    planned_start TEXT
        CHECK (
            planned_start IS NULL
            OR (
                length(planned_start) = 8
                AND substr(planned_start, 3, 1) = ':'
                AND substr(planned_start, 6, 1) = ':'
                AND substr(planned_start, 1, 2) BETWEEN '00' AND '23'
                AND substr(planned_start, 4, 2) BETWEEN '00' AND '59'
                AND substr(planned_start, 7, 2) BETWEEN '00' AND '59'
                AND time(planned_start) IS NOT NULL
                AND time(planned_start, '+0 seconds') = planned_start
            )
        ),
    planned_end TEXT
        CHECK (
            planned_end IS NULL
            OR (
                length(planned_end) = 8
                AND substr(planned_end, 3, 1) = ':'
                AND substr(planned_end, 6, 1) = ':'
                AND substr(planned_end, 1, 2) BETWEEN '00' AND '23'
                AND substr(planned_end, 4, 2) BETWEEN '00' AND '59'
                AND substr(planned_end, 7, 2) BETWEEN '00' AND '59'
                AND time(planned_end) IS NOT NULL
                AND time(planned_end, '+0 seconds') = planned_end
            )
        ),
    duration_minutes INTEGER
        CHECK (
            duration_minutes IS NULL
            OR (
                typeof(duration_minutes) = 'integer'
                AND duration_minutes >= 0
            )
        ),
    time_mode TEXT NOT NULL DEFAULT 'flexible'
        CHECK (time_mode IN ('fixed', 'suggested', 'flexible')),
    priority TEXT NOT NULL DEFAULT 'core'
        CHECK (priority IN ('core', 'optional')),
    status TEXT NOT NULL DEFAULT 'planned'
        CHECK (status IN ('planned', 'completed', 'skipped')),
    description TEXT,
    user_note TEXT,
    rating INTEGER
        CHECK (
            rating IS NULL
            OR (typeof(rating) = 'integer' AND rating BETWEEN 1 AND 5)
        ),
    skip_reason TEXT,
    actual_duration_minutes INTEGER
        CHECK (
            actual_duration_minutes IS NULL
            OR (
                typeof(actual_duration_minutes) = 'integer'
                AND actual_duration_minutes >= 0
            )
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
    FOREIGN KEY (day_id) REFERENCES days(id) ON DELETE CASCADE,
    FOREIGN KEY (place_id) REFERENCES places(id) ON DELETE RESTRICT,
    UNIQUE (day_id, position),
    CHECK (
        planned_start IS NULL
        OR planned_end IS NULL
        OR planned_start <= planned_end
    ),
    CHECK (created_at <= updated_at)
);

CREATE INDEX index_days_stable_order
    ON days (trip_id, position, date, id);

CREATE INDEX index_places_stable_order
    ON places (name, id);

CREATE INDEX index_itinerary_items_place_id
    ON itinerary_items (place_id);

CREATE INDEX index_itinerary_items_stable_order
    ON itinerary_items (day_id, position, id);
