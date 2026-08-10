-- A conforming 0001 write cannot contain incomplete or out-of-range
-- coordinates. SQLite rechecks existing table constraints while adding a
-- column, so temporarily ignoring CHECK constraints lets this defensive
-- migration preserve and safely downgrade rows produced by an older tool or
-- a previously disabled constraint without rewriting raw coordinate data.
PRAGMA ignore_check_constraints = ON;

ALTER TABLE places
ADD COLUMN source_provider TEXT NOT NULL DEFAULT 'manual'
    CHECK (source_provider IN ('amap', 'manual'));

ALTER TABLE places
ADD COLUMN source_ref TEXT;

ALTER TABLE places
ADD COLUMN source_fetched_at TEXT
    CHECK (
        source_fetched_at IS NULL
        OR (
            datetime(source_fetched_at) IS NOT NULL
            AND strftime(
                '%Y-%m-%dT%H:%M:%fZ',
                source_fetched_at
            ) = source_fetched_at
            AND substr(source_fetched_at, 1, 4) BETWEEN '0001' AND '9999'
            AND (
                substr(source_fetched_at, 12, 2) GLOB '[0-1][0-9]'
                OR substr(source_fetched_at, 12, 2) GLOB '2[0-3]'
            )
            AND substr(source_fetched_at, -1, 1) = 'Z'
        )
    );

ALTER TABLE places
ADD COLUMN coordinate_system TEXT NOT NULL DEFAULT 'unknown'
    CHECK (coordinate_system IN ('unknown', 'gcj02', 'wgs84'));

-- SQLite trim(X) only removes spaces. This explicit character set covers
-- ASCII tab, line feed, vertical tab, form feed, carriage return, and space
-- while preserving every stored provider identifier byte-for-byte.
UPDATE places AS candidate
SET
    source_provider = 'amap',
    source_ref = candidate.amap_poi_id
WHERE typeof(candidate.amap_poi_id) = 'text'
  AND length(
      trim(
          candidate.amap_poi_id,
          char(9) || char(10) || char(11) || char(12) || char(13) || char(32)
      )
  ) > 0
  AND NOT EXISTS (
      SELECT 1
      FROM places AS earlier
      WHERE earlier.amap_poi_id = candidate.amap_poi_id
        AND (
            earlier.created_at < candidate.created_at
            OR (
                earlier.created_at = candidate.created_at
                AND earlier.id < candidate.id
            )
        )
  );

UPDATE places
SET
    coordinate_system = 'unknown',
    needs_location_review = 1
WHERE needs_location_review != 0
   OR longitude IS NULL
   OR latitude IS NULL
   OR typeof(longitude) NOT IN ('integer', 'real')
   OR typeof(latitude) NOT IN ('integer', 'real')
   OR longitude NOT BETWEEN -180.0 AND 180.0
   OR latitude NOT BETWEEN -90.0 AND 90.0;

UPDATE places
SET
    coordinate_system = 'gcj02',
    needs_location_review = 0
WHERE needs_location_review = 0
  AND longitude IS NOT NULL
  AND latitude IS NOT NULL
  AND typeof(longitude) IN ('integer', 'real')
  AND typeof(latitude) IN ('integer', 'real')
  AND longitude BETWEEN -180.0 AND 180.0
  AND latitude BETWEEN -90.0 AND 90.0;

PRAGMA ignore_check_constraints = OFF;

CREATE TRIGGER trigger_places_provider_identity_insert
BEFORE INSERT ON places
FOR EACH ROW
WHEN NOT (
    (NEW.source_provider = 'manual' AND NEW.source_ref IS NULL)
    OR (
        NEW.source_provider = 'amap'
        AND typeof(NEW.source_ref) = 'text'
        AND length(
            trim(
                NEW.source_ref,
                char(9) || char(10) || char(11)
                    || char(12) || char(13) || char(32)
            )
        ) > 0
    )
)
BEGIN
    SELECT RAISE(ABORT, 'invalid place provider identity');
END;

CREATE TRIGGER trigger_places_provider_identity_update
BEFORE UPDATE OF source_provider, source_ref ON places
FOR EACH ROW
WHEN NOT (
    (NEW.source_provider = 'manual' AND NEW.source_ref IS NULL)
    OR (
        NEW.source_provider = 'amap'
        AND typeof(NEW.source_ref) = 'text'
        AND length(
            trim(
                NEW.source_ref,
                char(9) || char(10) || char(11)
                    || char(12) || char(13) || char(32)
            )
        ) > 0
    )
)
BEGIN
    SELECT RAISE(ABORT, 'invalid place provider identity');
END;

CREATE UNIQUE INDEX index_places_authoritative_source_identity
    ON places (source_provider, source_ref)
    WHERE source_provider = 'amap' AND source_ref IS NOT NULL;
