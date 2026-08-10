ALTER TABLE itinerary_items
ADD COLUMN event_id TEXT
    REFERENCES trip_events(id) ON DELETE CASCADE;

ALTER TABLE itinerary_items
ADD COLUMN event_role TEXT
    CHECK (
        event_role IS NULL
        OR (
            typeof(event_role) = 'text'
            AND event_role IN (
                'single',
                'departure',
                'arrival',
                'check_in',
                'check_out'
            )
        )
    );

CREATE UNIQUE INDEX index_itinerary_items_event_role_unique
    ON itinerary_items (event_id, event_role)
    WHERE event_id IS NOT NULL;

CREATE TRIGGER trigger_itinerary_items_event_link_pair_insert
BEFORE INSERT ON itinerary_items
FOR EACH ROW
WHEN (NEW.event_id IS NULL) != (NEW.event_role IS NULL)
BEGIN
    SELECT RAISE(ABORT, 'invalid itinerary event link pair');
END;

CREATE TRIGGER trigger_itinerary_items_event_link_pair_update
BEFORE UPDATE OF event_id, event_role ON itinerary_items
FOR EACH ROW
WHEN (NEW.event_id IS NULL) != (NEW.event_role IS NULL)
BEGIN
    SELECT RAISE(ABORT, 'invalid itinerary event link pair');
END;

CREATE TRIGGER trigger_itinerary_items_event_trip_insert
BEFORE INSERT ON itinerary_items
FOR EACH ROW
WHEN NEW.event_id IS NOT NULL
    AND NOT EXISTS (
        SELECT 1
        FROM days AS projection_day
        JOIN trip_events AS projection_event
          ON projection_event.id = NEW.event_id
        WHERE projection_day.id = NEW.day_id
          AND projection_day.trip_id = projection_event.trip_id
    )
BEGIN
    SELECT RAISE(ABORT, 'itinerary event and day must belong to same trip');
END;

CREATE TRIGGER trigger_itinerary_items_event_trip_update
BEFORE UPDATE OF day_id, event_id ON itinerary_items
FOR EACH ROW
WHEN NEW.event_id IS NOT NULL
    AND NOT EXISTS (
        SELECT 1
        FROM days AS projection_day
        JOIN trip_events AS projection_event
          ON projection_event.id = NEW.event_id
        WHERE projection_day.id = NEW.day_id
          AND projection_day.trip_id = projection_event.trip_id
    )
BEGIN
    SELECT RAISE(ABORT, 'itinerary event and day must belong to same trip');
END;

CREATE TRIGGER trigger_days_event_trip_update
BEFORE UPDATE OF trip_id ON days
FOR EACH ROW
WHEN EXISTS (
    SELECT 1
    FROM itinerary_items AS projection
    JOIN trip_events AS projection_event
      ON projection_event.id = projection.event_id
    WHERE projection.day_id = OLD.id
      AND projection_event.trip_id != NEW.trip_id
)
BEGIN
    SELECT RAISE(ABORT, 'itinerary event and day must belong to same trip');
END;

CREATE TRIGGER trigger_trip_events_projection_trip_update
BEFORE UPDATE OF trip_id ON trip_events
FOR EACH ROW
WHEN EXISTS (
    SELECT 1
    FROM itinerary_items AS projection
    JOIN days AS projection_day
      ON projection_day.id = projection.day_id
    WHERE projection.event_id = OLD.id
      AND projection_day.trip_id != NEW.trip_id
)
BEGIN
    SELECT RAISE(ABORT, 'itinerary event and day must belong to same trip');
END;

CREATE TRIGGER trigger_itinerary_items_event_role_insert
BEFORE INSERT ON itinerary_items
FOR EACH ROW
WHEN NEW.event_id IS NOT NULL
    AND NOT EXISTS (
        SELECT 1
        FROM trip_events AS projection_event
        WHERE projection_event.id = NEW.event_id
          AND (
              (
                  projection_event.category = 'transport'
                  AND NEW.event_role IN ('single', 'departure', 'arrival')
              )
              OR (
                  projection_event.category = 'lodging'
                  AND NEW.event_role IN ('check_in', 'check_out')
              )
              OR (
                  projection_event.category IN ('activity', 'dining', 'other')
                  AND NEW.event_role = 'single'
              )
          )
    )
BEGIN
    SELECT RAISE(ABORT, 'event role is incompatible with event category');
END;

CREATE TRIGGER trigger_itinerary_items_event_role_update
BEFORE UPDATE OF event_id, event_role ON itinerary_items
FOR EACH ROW
WHEN NEW.event_id IS NOT NULL
    AND NOT EXISTS (
        SELECT 1
        FROM trip_events AS projection_event
        WHERE projection_event.id = NEW.event_id
          AND (
              (
                  projection_event.category = 'transport'
                  AND NEW.event_role IN ('single', 'departure', 'arrival')
              )
              OR (
                  projection_event.category = 'lodging'
                  AND NEW.event_role IN ('check_in', 'check_out')
              )
              OR (
                  projection_event.category IN ('activity', 'dining', 'other')
                  AND NEW.event_role = 'single'
              )
          )
    )
BEGIN
    SELECT RAISE(ABORT, 'event role is incompatible with event category');
END;

CREATE TRIGGER trigger_trip_events_projection_role_update
BEFORE UPDATE OF category ON trip_events
FOR EACH ROW
WHEN EXISTS (
    SELECT 1
    FROM itinerary_items AS projection
    WHERE projection.event_id = OLD.id
      AND NOT (
          (NEW.category = 'transport'
              AND projection.event_role IN ('single', 'departure', 'arrival'))
          OR (NEW.category = 'lodging'
              AND projection.event_role IN ('check_in', 'check_out'))
          OR (NEW.category IN ('activity', 'dining', 'other')
              AND projection.event_role = 'single')
      )
)
BEGIN
    SELECT RAISE(ABORT, 'event role is incompatible with event category');
END;
