import Foundation
import GRDB

// Column names are part of the v1 snapshot contract. Only these static definitions
// feed the schema generator. Values from trips and proposals use bound parameters.
enum Schema {
    static let metadata = """
        uuid TEXT PRIMARY KEY NOT NULL CHECK(length(uuid)=36),
        created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
        updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
        device_id TEXT NOT NULL, sync_version INTEGER NOT NULL DEFAULT 1 CHECK(sync_version>0),
        deleted_at TEXT
        """
    static let trip = "trip_id TEXT NOT NULL REFERENCES trips(uuid)"
    static let byTrip = "UNIQUE(trip_id,uuid)"
    static let byDay = "FOREIGN KEY(trip_id,day_id) REFERENCES trip_days(trip_id,uuid)"
    static let byItem = "FOREIGN KEY(trip_id,item_id) REFERENCES itinerary_items(trip_id,uuid)"
    static let tables: [(String, String)] = [
        (
            "trips",
            """
            name TEXT NOT NULL CHECK(length(trim(name))>0), start_date TEXT, end_date TEXT,
            timezone TEXT NOT NULL, base_currency TEXT NOT NULL DEFAULT 'CNY',
            budget_minor INTEGER CHECK(budget_minor>=0), status TEXT NOT NULL DEFAULT 'planning',
            default_transport TEXT NOT NULL DEFAULT 'walk', preferences TEXT NOT NULL DEFAULT '{}' CHECK(json_valid(preferences)),
            CHECK((start_date IS NULL AND end_date IS NULL) OR
                  (start_date IS NOT NULL AND end_date IS NOT NULL AND start_date<=end_date))
            """
        ),
        (
            "trip_destinations",
            """
            \(trip), name TEXT NOT NULL, position INTEGER NOT NULL, arrival_date TEXT, departure_date TEXT,
            timezone TEXT NOT NULL, \(byTrip)
            """
        ),
        (
            "trip_days",
            """
            \(trip), date TEXT NOT NULL, title TEXT NOT NULL DEFAULT '', timezone TEXT NOT NULL,
            start_minute INTEGER NOT NULL DEFAULT 540 CHECK(start_minute BETWEEN 0 AND 1439), \(byTrip)
            """
        ),
        (
            "day_destinations",
            """
            \(trip), day_id TEXT NOT NULL, destination_id TEXT NOT NULL, position INTEGER NOT NULL, \(byDay),
            FOREIGN KEY(trip_id,destination_id) REFERENCES trip_destinations(trip_id,uuid)
            """
        ),
        (
            "trip_members",
            """
            \(trip), name TEXT NOT NULL, is_owner INTEGER NOT NULL DEFAULT 0 CHECK(is_owner IN (0,1)),
            display_order INTEGER NOT NULL, \(byTrip)
            """
        ),
        (
            "places",
            """
            name TEXT NOT NULL, city TEXT NOT NULL, category TEXT NOT NULL,
            address TEXT NOT NULL DEFAULT '', latitude REAL, longitude REAL, coordinate_system TEXT,
            coordinate_source TEXT, verified INTEGER NOT NULL DEFAULT 0 CHECK(verified IN (0,1)),
            CHECK((latitude IS NULL AND longitude IS NULL AND coordinate_system IS NULL AND verified=0)
               OR (latitude IS NOT NULL AND longitude IS NOT NULL AND latitude BETWEEN -90 AND 90
                   AND longitude BETWEEN -180 AND 180 AND coordinate_source IS NOT NULL
                   AND coordinate_system IS NOT NULL AND coordinate_system IN ('WGS84','GCJ02','MapKit')))
            """
        ),
        (
            "place_sources",
            "place_id TEXT NOT NULL REFERENCES places(uuid), source_ref TEXT NOT NULL, source_url TEXT, verified_at TEXT"
        ),
        (
            "trip_places",
            """
            \(trip), place_id TEXT NOT NULL REFERENCES places(uuid), note TEXT NOT NULL DEFAULT '',
            priority INTEGER NOT NULL DEFAULT 0, \(byTrip)
            """
        ),
        (
            "bookings",
            """
            \(trip), type TEXT NOT NULL, provider TEXT, reference TEXT, start_at TEXT, end_at TEXT,
            amount_minor INTEGER, currency TEXT, source_fingerprint TEXT, status TEXT, \(byTrip)
            """
        ),
        (
            "booking_segments",
            """
            \(trip), booking_id TEXT NOT NULL, origin_place_id TEXT REFERENCES places(uuid),
            destination_place_id TEXT REFERENCES places(uuid), departure_time TEXT, arrival_time TEXT,
            FOREIGN KEY(trip_id,booking_id) REFERENCES bookings(trip_id,uuid)
            """
        ),
        (
            "itinerary_items",
            """
            \(trip), day_id TEXT NOT NULL, place_id TEXT NOT NULL, position TEXT COLLATE BINARY NOT NULL CHECK(length(position)>0),
            planned_duration INTEGER NOT NULL CHECK(planned_duration BETWEEN 1 AND 1440),
            fixed_minute INTEGER CHECK(fixed_minute BETWEEN 0 AND 1439),
            transport TEXT NOT NULL CHECK(transport IN ('walk','drive','taxi','transit')),
            manual_minutes INTEGER CHECK(manual_minutes BETWEEN 0 AND 1440), manual_from TEXT,
            booking_id TEXT, note TEXT NOT NULL DEFAULT '', origin_type TEXT NOT NULL DEFAULT 'planned',
            \(byTrip), \(byDay), FOREIGN KEY(trip_id,booking_id) REFERENCES bookings(trip_id,uuid),
            FOREIGN KEY(trip_id,place_id) REFERENCES trip_places(trip_id,place_id)
            """
        ),
        (
            "item_executions",
            """
            \(trip), item_id TEXT NOT NULL, actual_place_id TEXT REFERENCES places(uuid),
            actual_arrival TEXT, actual_departure TEXT, actual_position TEXT, skip_reason TEXT,
            status TEXT NOT NULL CHECK(status IN ('pending','done','skipped')), \(byItem)
            """
        ),
        ("itinerary_revisions", "\(trip), snapshot TEXT NOT NULL CHECK(json_valid(snapshot)), reason TEXT NOT NULL"),
        (
            "notes",
            "\(trip), day_id TEXT, item_id TEXT, content TEXT NOT NULL, kind TEXT NOT NULL, rating INTEGER CHECK(rating BETWEEN 1 AND 5), \(byDay), \(byItem), \(byTrip)"
        ),
        (
            "media_assets",
            """
            \(trip), note_id TEXT, remote_key TEXT NOT NULL, content_type TEXT, size_bytes INTEGER,
            checksum TEXT, captured_at TEXT, FOREIGN KEY(trip_id,note_id) REFERENCES notes(trip_id,uuid)
            """
        ),
        (
            "expenses",
            """
            \(trip), day_id TEXT, item_id TEXT, place_id TEXT REFERENCES places(uuid), payer_id TEXT,
            amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor>0),
            currency TEXT NOT NULL CHECK(length(currency)=3), category TEXT NOT NULL, spent_at TEXT NOT NULL,
            note TEXT, \(byTrip), \(byDay), \(byItem),
            FOREIGN KEY(trip_id,payer_id) REFERENCES trip_members(trip_id,uuid)
            """
        ),
        (
            "expense_splits",
            """
            \(trip), expense_id TEXT NOT NULL, member_id TEXT NOT NULL, amount_minor INTEGER NOT NULL
            CHECK(typeof(amount_minor)='integer' AND amount_minor>=0),
            FOREIGN KEY(trip_id,expense_id) REFERENCES expenses(trip_id,uuid),
            FOREIGN KEY(trip_id,member_id) REFERENCES trip_members(trip_id,uuid),
            UNIQUE(expense_id,member_id)
            """
        ),
    ]
    static func install(_ db: Database) throws {
        let version = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
        guard version == 0 || version == 1 else { throw TripError("数据库版本比应用新，请升级") }
        if version == 1 { return }
        try db.execute(
            sql: """
                CREATE TABLE local_device(id TEXT PRIMARY KEY);
                INSERT INTO local_device VALUES (?);
                CREATE TABLE change_log (
                  seq INTEGER PRIMARY KEY AUTOINCREMENT, op_id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
                  entity TEXT NOT NULL, record_id TEXT NOT NULL, device_id TEXT NOT NULL,
                  base_version INTEGER NOT NULL, sync_version INTEGER NOT NULL, operation TEXT NOT NULL,
                  updated_at TEXT NOT NULL, payload TEXT NOT NULL CHECK(json_valid(payload))
                );
                CREATE TABLE applied_proposals(uuid TEXT PRIMARY KEY, trip_id TEXT NOT NULL, result_id TEXT NOT NULL,
                    applied_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
                """, arguments: [UUID().uuidString])
        for (name, fields) in tables {
            try db.execute(sql: "CREATE TABLE \(name)(\(metadata), \(fields))")
            if name == "trip_places" {
                try db.execute(sql: "CREATE UNIQUE INDEX one_favorite ON trip_places(trip_id,place_id)")
            }
            let columns = try db.columns(in: name).map { "'\($0.name)',NEW.\"\($0.name)\"" }.joined(separator: ",")
            for op in ["INSERT", "UPDATE"] {
                let version = op == "INSERT" ? "0" : "OLD.sync_version"
                try db.execute(
                    sql: """
                        CREATE TRIGGER log_\(name)_\(op) AFTER \(op) ON \(name) BEGIN
                          SELECT CASE WHEN NEW.sync_version != \(version)+1 THEN RAISE(ABORT,'invalid sync version') END;
                          INSERT INTO change_log(entity,record_id,device_id,base_version,sync_version,operation,updated_at,payload)
                          VALUES('\(name)',NEW.uuid,NEW.device_id,\(version),NEW.sync_version,
                            CASE WHEN NEW.deleted_at IS NULL THEN 'upsert' ELSE 'delete' END,
                            NEW.updated_at,json_object(\(columns)));
                        END;
                        """)
            }
        }
        try db.execute(
            sql: """
                CREATE UNIQUE INDEX active_date ON trip_days(trip_id,date) WHERE deleted_at IS NULL;
                CREATE UNIQUE INDEX active_execution ON item_executions(item_id) WHERE deleted_at IS NULL;
                CREATE UNIQUE INDEX active_source ON place_sources(place_id,source_ref) WHERE deleted_at IS NULL;
                CREATE INDEX plan_order ON itinerary_items(day_id,position,uuid) WHERE deleted_at IS NULL;
                CREATE INDEX places_title ON places(city,name) WHERE deleted_at IS NULL;
                CREATE INDEX trip_changes ON change_log(entity,record_id,seq);
                PRAGMA user_version=1;
                """)
    }

    static func staging(_ db: Database) throws {
        try db.execute(
            sql: """
                CREATE TABLE IF NOT EXISTS staging_batches(
                  \(metadata), trip_id TEXT NOT NULL, source_ref TEXT NOT NULL, request_id TEXT UNIQUE,
                  status TEXT NOT NULL CHECK(status IN ('draft','submitted','reviewed'))
                );
                CREATE TABLE IF NOT EXISTS staging_items(
                  \(metadata), batch_id TEXT NOT NULL REFERENCES staging_batches(uuid),
                  kind TEXT NOT NULL CHECK(kind IN ('place','move','booking')),
                  payload TEXT NOT NULL CHECK(json_valid(payload)), fingerprint TEXT NOT NULL,
                  decision TEXT CHECK(decision IN ('accepted','rejected')), result_id TEXT,
                  UNIQUE(batch_id,fingerprint)
                );
                CREATE INDEX IF NOT EXISTS queue_status ON staging_batches(trip_id,status);
                """)
    }
}
