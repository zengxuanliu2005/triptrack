import Foundation
import GRDB

extension Store {
    // A restore is an atomically inserted new trip. Re-key both the plan and
    // its causal history, leaving the old channel and any pending changes intact.
    @discardableResult package func recover(_ data: Data) throws -> String {
        try recover(data, attachments: [:])
    }

    func recover(_ data: Data, attachments: [String: [String]]) throws -> String {
        try require(!agent, "只能在 Mac 恢复")
        let backup = try TravelFile.read(data, JourneyBackup.self)
        let p = backup.plan
        try p.validate()
        try Self.validateStream(backup.changes, plan: p)
        let trip = freshID()
        let me = try deviceID
        var ids = [p.id: trip]
        for id in p.stops.map(\.id) + p.days.map(\.id) + p.places.map(\.id) + p.members.map(\.id)
            + backup.changes.map(\.id)
        {
            try require(ids[id] == nil, "重复编号")
            ids[id] = freshID()
        }
        for order in p.reservations ?? [] { ids[order.id] = freshID() }
        for e in backup.changes {
            if let g = e.group, ids[g] == nil { ids[g] = freshID() }
            if let s = e.station, ids[s] == nil { ids[s] = freshID() }
            if let d = e.day, ids[d] == nil { ids[d] = freshID() }
        }
        func ref(_ id: String) -> String {
            if let direct = ids[id] { return direct }
            let parts = id.split(separator: "/")
            if parts.count == 2, let root = ids[String(parts[0])], ["0", "1"].contains(parts[1]) {
                return root + "/" + parts[1]
            }
            return id
        }
        func mapped(_ x: Any) -> Any {
            if let s = x as? String { return ref(s) }
            if let a = x as? [Any] { return a.map(mapped) }
            if let o = x as? [String: Any] {
                return Dictionary(uniqueKeysWithValues: o.map { (ref($0.key), mapped($0.value)) })
            }
            return x
        }
        let deviceSQL = "(SELECT id FROM local_device)"
        try main.write { db in
            try db.execute(
                sql:
                    "INSERT INTO trips(uuid,device_id,name,start_date,end_date,timezone,base_currency) VALUES(?,\(deviceSQL),?,?,?,?,?)",
                arguments: [
                    trip, String(p.trip.name.prefix(150)) + "（恢复）", p.trip.startDate, p.trip.endDate, p.trip.timezone,
                    p.trip.baseCurrency,
                ])
            for (i, m) in p.members.enumerated() {
                try db.execute(
                    sql:
                        "INSERT INTO trip_members(uuid,device_id,trip_id,name,is_owner,display_order) VALUES(?,\(deviceSQL),?,?,?,?)",
                    arguments: [ref(m.id), trip, m.name, m.isOwner, i])
            }
            var last: String?
            var cityID = ""
            for (i, d) in p.days.enumerated() {
                if last != d.city {
                    cityID = freshID()
                    try db.execute(
                        sql:
                            "INSERT INTO trip_destinations(uuid,device_id,trip_id,name,timezone,position,arrival_date) VALUES(?,\(deviceSQL),?,?,?,?,?)",
                        arguments: [cityID, trip, d.city, d.timezone, i, d.date])
                    last = d.city
                }
                try db.execute(
                    sql:
                        "INSERT INTO trip_days(uuid,device_id,trip_id,date,title,timezone,start_minute) VALUES(?,\(deviceSQL),?,?,?,?,?)",
                    arguments: [ref(d.id), trip, d.date, d.title, d.timezone, d.startMinute])
                try db.execute(
                    sql:
                        "INSERT INTO day_destinations(uuid,device_id,trip_id,day_id,destination_id,position) VALUES(?,\(deviceSQL),?,?,?,0)",
                    arguments: [freshID(), trip, ref(d.id), cityID])
            }
            for place in p.places {
                let id = ref(place.id)
                if let lines = place.highlights { try Self.saveHighlights(db, place: id, highlights: lines) }
                try db.execute(
                    sql:
                        "INSERT INTO places(uuid,device_id,name,city,category,address,latitude,longitude,coordinate_system,coordinate_source,verified) VALUES(?,\(deviceSQL),?,?,?,?,?,?,?,?,?)",
                    arguments: [
                        id, place.name, place.city, place.category, place.address, place.latitude, place.longitude,
                        place.coordinateSystem, place.coordinateSource, place.verified,
                    ])
                try db.execute(
                    sql: "INSERT INTO trip_places(uuid,device_id,trip_id,place_id) VALUES(?,\(deviceSQL),?,?)",
                    arguments: [freshID(), trip, id])
            }
            for order in p.reservations ?? [] {
                let id = ref(order.id)
                if let names = attachments[order.id] {
                    try db.execute(
                        sql: "INSERT INTO journey_meta(key,body) VALUES(?,?)",
                        arguments: ["files/" + id, try Codec.data(names)])
                }
                try db.execute(
                    sql:
                        "INSERT INTO bookings(uuid,device_id,trip_id,type,provider,reference,start_at,end_at,status) VALUES(?,\(deviceSQL),?,?,?,?,?,?,?)",
                    arguments: [
                        id, trip, order.category, order.name, order.reference, order.start, order.end,
                        order.origin == nil ? "draft" : "confirmed",
                    ])
                if let origin = order.origin {
                    try db.execute(
                        sql:
                            "INSERT INTO booking_segments(uuid,device_id,trip_id,booking_id,origin_place_id,destination_place_id,departure_time,arrival_time) VALUES(?,\(deviceSQL),?,?,?,?,?,?)",
                        arguments: [
                            freshID(), trip, id, ref(origin), order.destination.map(ref), order.start, order.end,
                        ])
                }
            }
            for stop in p.stops {
                try db.execute(
                    sql:
                        "INSERT INTO itinerary_items(uuid,device_id,trip_id,day_id,place_id,position,planned_duration,transport,fixed_minute,manual_minutes,manual_from,note,booking_id,origin_type) VALUES(?,\(deviceSQL),?,?,?,?,?,?,?,?,?,?,?,?)",
                    arguments: [
                        ref(stop.id), trip, ref(stop.dayId), ref(stop.placeId), stop.position, stop.plannedDuration,
                        stop.transport.rawValue, stop.fixedMinute, stop.manualMinutes, stop.manualFrom.map(ref),
                        stop.note, stop.bookingId.map(ref), stop.originType ?? "planned",
                    ])
            }
            for (i, e) in backup.changes.enumerated() {
                let raw = try JSONSerialization.jsonObject(with: Codec.data(e.value))
                let value = try JSONDecoder().decode(
                    FieldValue.self, from: JSONSerialization.data(withJSONObject: mapped(raw)))
                let key = e.key.split(separator: "/").map { ref(String($0)) }.joined(separator: "/")
                var base = e.base.map { $0.split(separator: "/").map { ref(String($0)) }.joined(separator: "/") }
                if key.hasPrefix("order/"), let day = e.day,
                    base == TravelState(plan: p).baseline(key: e.key, day: day, station: e.station)
                {
                    base = Codec.hash(
                        Data(p.planned(day).map { ref($0.id) + "@" + $0.position }.joined(separator: "|").utf8))
                }
                let copy = FieldEvent(
                    id: ref(e.id), device: me, trip: trip, generation: trip, seq: i + 1, key: key,
                    parents: e.parents.map(ref), day: e.day.map(ref), station: e.station.map(ref), base: base,
                    time: e.time, value: value, group: e.group.map(ref), groupSize: e.groupSize)
                try Self.append(db, copy)
            }
        }
        return trip
    }
}
