import Foundation
import GRDB

private struct PlanSnapshot: Encodable {
    let days: [Day]
    let items: [Stop]
    let places: [Place]
}

extension Store {
    @discardableResult
    package func savePlace(
        trip: String, name: String, city: String, category: String, address: String = "",
        point: Point? = nil, merge: String? = nil, source: String? = nil
    ) throws -> String {
        try main.write { db in
            try Self.addPlace(
                db, trip: trip, name: name, city: city, category: category, address: address,
                point: point, merge: merge, source: source)
        }
    }

    static func addPlace(
        _ db: Database, trip: String, name: String, city: String, category: String,
        address: String, point: Point?, merge: String?, source: String?
    ) throws -> String {
        try checkTrip(db, trip)
        let n = try clean(name)
        let c = try clean(city)
        let a = try clean(address, 500, optional: true)
        let k = try clean(category, 40)
        if let p = point { try require(p.valid, "坐标或来源无效") }
        let id = merge ?? freshID()
        if merge == nil {
            try db.execute(
                sql: """
                    INSERT INTO places(uuid,device_id,name,city,category,address,latitude,longitude,coordinate_system,coordinate_source,verified)
                    VALUES(?,\(device),?,?,?,?,?,?,?,?,?)
                    """,
                arguments: [
                    id, n, c, k, a, point?.latitude, point?.longitude, point?.system, point?.source, point != nil,
                ])
        } else {
            try require(
                try Place.fetchOne(db, sql: "SELECT * FROM places WHERE uuid=? AND \(active)", arguments: [id]) != nil,
                "要合并的地点不存在")
        }
        if let source {
            let ref = try clean(source, 1000)
            try db.execute(
                sql:
                    "INSERT OR IGNORE INTO place_sources(uuid,device_id,place_id,source_ref,source_url) VALUES(?,\(device),?,?,?)",
                arguments: [freshID(), id, ref, ref.hasPrefix("https://") ? ref : nil])
        }
        try db.execute(
            sql: """
                INSERT INTO trip_places(uuid,device_id,trip_id,place_id) VALUES(?,\(device),?,?)
                ON CONFLICT(trip_id,place_id) DO UPDATE SET deleted_at=NULL,\(stamp) WHERE deleted_at IS NOT NULL
                """, arguments: [freshID(), trip, id])
        return id
    }

    package func locate(_ id: String, point: Point, address: String) throws {
        try require(point.valid, "坐标无效")
        try main.write { db in
            try db.execute(
                sql: """
                    UPDATE places SET latitude=?, longitude=?, coordinate_system=?, coordinate_source=?, verified=1,
                    address=coalesce(nullif(?,''),address), \(stamp) WHERE uuid=? AND \(active)
                    """,
                arguments: [
                    point.latitude, point.longitude, point.system, point.source,
                    try clean(address, 500, optional: true), id,
                ])
            try single(db)
        }
    }

    package func unfavorite(_ id: String, trip: String) throws {
        try main.write { db in
            let used = try Int.fetchOne(
                db, sql: "SELECT count(*) FROM itinerary_items WHERE place_id=? AND trip_id=? AND \(active)",
                arguments: [id, trip])
            try require(used == 0, "此地点仍在行程中，请先移除对应行程")
            try db.execute(
                sql:
                    "UPDATE trip_places SET deleted_at=\(nowSQL),\(stamp) WHERE trip_id=? AND place_id=? AND \(active)",
                arguments: [trip, id])
            try single(db)
        }
    }

    // A real day edit changes one fractional key. Only equal keys from offline
    // writers or exhaustion of the key budget require a local day rebalance.
    static func rank(_ db: Database, day: String, excluding: String?, before: String?) throws -> String {
        let sorted = try ordered(db, day: day).filter { $0.id != excluding }
        let i: Int
        if let before {
            guard let idx = sorted.firstIndex(where: { $0.id == before }) else { throw TripError("目标位置已变化") }
            i = idx
        } else {
            i = sorted.count
        }
        func key(_ positions: [String]) throws -> String {
            try Rank.between(i == 0 ? nil : positions[i - 1], i == positions.count ? nil : positions[i])
        }
        if let value = try? key(sorted.map(\.position)) { return value }
        let keys = sorted.indices.map(Rank.balanced)
        for (item, k) in zip(sorted, keys) {
            try db.execute(sql: "UPDATE itinerary_items SET position=?,\(stamp) WHERE uuid=?", arguments: [k, item.id])
        }
        return try key(keys)
    }

    @discardableResult
    package func insert(
        trip: String, day: String, place: String, before: String? = nil,
        duration: Int = 60, mode: Mode = .walk, fixed: Int? = nil
    ) throws -> String {
        try main.write { db in
            try Self.insert(
                db, trip: trip, day: day, place: place, before: before, duration: duration, mode: mode, fixed: fixed)
        }
    }
    static func insert(
        _ db: Database, trip: String, day: String, place: String, before: String?,
        duration: Int, mode: Mode, fixed: Int?, booking: String? = nil, side: Int = 0
    ) throws -> String {
        try checkTrip(db, trip)
        try require(
            try Int.fetchOne(
                db,
                sql: """
                    SELECT count(*) FROM trip_days d JOIN trip_places t ON d.trip_id=t.trip_id
                    WHERE d.trip_id=? AND d.uuid=? AND t.place_id=? AND d.deleted_at IS NULL AND t.deleted_at IS NULL
                    """, arguments: [trip, day, place]) == 1, "地点与日期必须属于当前旅行")
        let key = try rank(db, day: day, excluding: nil, before: before)
        let id = freshID()
        try db.execute(
            sql: """
                INSERT INTO itinerary_items(uuid,device_id,trip_id,day_id,place_id,position,planned_duration,transport,fixed_minute,booking_id,origin_type)
                VALUES(?,\(device),?,?,?,?,?,?,?,?,?)
                """,
            arguments: [
                id, trip, day, place, key, duration, mode.rawValue, fixed, booking,
                booking == nil ? "planned" : "booking\(side)",
            ])
        return id
    }
    package func move(_ stop: Stop, day: String, before: String?) throws {
        if before == stop.id && day == stop.dayId { return }
        try main.write { db in
            try Self.move(db, trip: stop.tripId, item: stop.id, version: stop.syncVersion, day: day, before: before)
        }
    }
    static func move(_ db: Database, trip: String, item: String, version: Int, day: String, before: String?) throws {
        try require(
            try Int.fetchOne(
                db, sql: "SELECT count(*) FROM trip_days WHERE uuid=? AND trip_id=? AND \(active)",
                arguments: [day, trip]) == 1, "目标日期无效")
        let key = try rank(db, day: day, excluding: item, before: before)
        try db.execute(
            sql: """
                UPDATE itinerary_items SET day_id=?,position=?,manual_minutes=NULL,manual_from=NULL,\(stamp)
                WHERE uuid=? AND trip_id=? AND sync_version=? AND \(active)
                """, arguments: [day, key, item, trip, version])
        try single(db)
    }
    package func edit(
        _ item: Stop, duration: Int, fixed: Int?, mode: Mode,
        manual: Int?, previous: String?, note: String
    ) throws {
        try main.write { db in
            if manual != nil {
                let list = try Self.ordered(db, day: item.dayId)
                guard let idx = list.firstIndex(where: { $0.id == item.id }), idx > 0,
                    list[idx - 1].id == previous
                else { throw TripError("上一站已变化，请重新设置用时") }
            }
            try db.execute(
                sql: """
                    UPDATE itinerary_items SET planned_duration=?,fixed_minute=?,transport=?,manual_minutes=?,manual_from=?,note=?,\(stamp)
                    WHERE uuid=? AND sync_version=? AND \(active)
                    """,
                arguments: [
                    duration, fixed, mode.rawValue, manual, manual == nil ? nil : previous,
                    try clean(note, 2000, optional: true), item.id, item.syncVersion,
                ])
            try single(db)
        }
    }
    package func remove(_ item: Stop) throws {
        try main.write { db in
            try db.execute(
                sql:
                    "UPDATE itinerary_items SET deleted_at=\(nowSQL),\(stamp) WHERE uuid=? AND sync_version=? AND \(active)",
                arguments: [item.id, item.syncVersion])
            try single(db)
        }
    }
    package func start(_ day: Day, minute: Int) throws {
        try main.write { db in
            try db.execute(
                sql: "UPDATE trip_days SET start_minute=?,\(stamp) WHERE uuid=? AND sync_version=? AND \(active)",
                arguments: [minute, day.id, day.syncVersion])
            try single(db)
        }
    }
    package func freeze(_ trip: String) throws {
        try main.write { db in
            let items = try Stop.fetchAll(
                db, sql: "SELECT * FROM itinerary_items WHERE trip_id=? AND \(active) ORDER BY day_id,position,uuid",
                arguments: [trip])
            let days = try Day.fetchAll(
                db, sql: "SELECT d.*, '' AS city FROM trip_days d WHERE trip_id=? AND \(active) ORDER BY date",
                arguments: [trip])
            let places = try Place.fetchAll(
                db,
                sql:
                    "SELECT * FROM places WHERE uuid IN (SELECT place_id FROM itinerary_items WHERE trip_id=? AND \(active))",
                arguments: [trip])
            let body = String(
                decoding: try JSONEncoder().encode(PlanSnapshot(days: days, items: items, places: places)),
                as: UTF8.self)
            try db.execute(
                sql:
                    "INSERT INTO itinerary_revisions(uuid,device_id,trip_id,snapshot,reason) VALUES(?,\(device),?,?,'出发前计划')",
                arguments: [freshID(), trip, body])
        }
    }
}

extension Store {
    package func savePlaceAndSchedule(
        trip: String, name: String, city: String, category: String, address: String, point: Point?,
        day: String?, before: String?, merge: String? = nil
    ) throws -> String {
        try main.write { db in
            let id = try Self.addPlace(
                db, trip: trip, name: name, city: city, category: category, address: address, point: point,
                merge: merge, source: nil)
            guard let day else { return id }
            return try Self.insert(
                db, trip: trip, day: day, place: id, before: before, duration: 60, mode: .walk, fixed: nil)
        }
    }
}
