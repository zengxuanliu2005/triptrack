import Foundation
import GRDB

package struct Endpoint: Codable, Hashable {
    package let name: String
    package let city: String
    package let address: String?
    package let placeId: String?
    package let beforeId: String?
    package init(name: String, city: String, address: String? = nil, placeId: String? = nil, beforeId: String? = nil) {
        self.name = name
        self.city = city
        self.address = address
        self.placeId = placeId
        self.beforeId = beforeId
    }
    func validate(_ raw: Any?) throws {
        guard let object = raw as? [String: Any],
            Set(object.keys).isSubset(of: ["name", "city", "address", "placeId", "beforeId"])
        else { throw TripError("订单地点只能提供名称、城市、地址或已存在的引用") }
        _ = try clean(name)
        _ = try clean(city)
        _ = try clean(address ?? "", 500, optional: true)
        for id in [placeId, beforeId].compactMap({ $0 }) { try require(UUID(uuidString: id) != nil, "地点或插入位置编号无效") }
    }
}
package struct Reservation: Codable, Hashable, Identifiable {
    package let id, category, name, start, end: String
    package let reference, origin, destination: String?
    package var type: String {
        switch category {
        case "hotel": return "住宿"
        case "train": return "高铁"
        case "rental": return "租车"
        default: return "航班"
        }
    }
    package var labels: [String] {
        category == "hotel" ? ["入住", "退房"] : category == "rental" ? ["取车", "还车"] : ["出发", "到达"]
    }
    package var dates: [String] { [String(start.prefix(10)), String(end.prefix(10))] }
    package var times: [String] { [start, end].map { String($0.dropFirst(11).prefix(5)) } }
    package func suggestions(_ plan: PublishedPlan) -> [QuickStop] {
        var results = [QuickStop]()
        for (side, place) in [origin, destination].enumerated() {
            guard let place, let p = plan.places.first(where: { $0.id == place }),
                let d = plan.days.first(where: { $0.date == dates[side] })
            else { continue }
            let parts = times[side].split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { continue }
            results.append(
                QuickStop(
                    booking: id, side: side, day: d.id, place: p, label: name + " · " + labels[side],
                    fixed: category == "hotel" ? nil : parts[0] * 60 + parts[1], clock: times[side]))
        }
        return results
    }
}

package struct QuickStop: Identifiable, Hashable {
    package let booking: String
    package let side: Int
    package let day: String
    package let place: Place
    package let label: String
    package let fixed: Int?
    package let clock: String
    package var id: String { booking + "/" + String(side) }
    package func added(in state: TravelState) -> Bool {
        let key = id
        let known = state.plan.stops.filter { $0.bookingId == booking }.map(\.id)
        let related = state.heads.values.compactMap { list -> String? in
            guard let e = list.first else { return nil }
            switch e.value {
            case .addition(let row), .replacement(let row): return row.ticket == key ? row.id : nil
            default: return nil
            }
        }
        if (known + related).contains(where: { id in
            guard let item = state.stop(id) else { return false }
            return item.ticket == key && item.parked != true && item.withdrawn != true
        }) {
            return true
        }
        return state.itinerary(day).contains { row in
            if row.ticket == key { return true }
            if row.ticket != nil { return false }
            return place.matches(row)
        }
    }
}

extension TravelState {
    package var reservations: [Reservation] { plan.reservations ?? [] }
    package func suggestions(_ day: String) -> [QuickStop] {
        reservations.flatMap { $0.suggestions(plan) }.filter { $0.day == day }.sorted {
            ($0.clock, $0.id) < ($1.clock, $1.id)
        }
    }
}

extension Store {
    package func reservations(_ trip: String) throws -> [Reservation] {
        try main.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT b.*,s.origin_place_id,s.destination_place_id FROM bookings b
                    LEFT JOIN booking_segments s ON s.booking_id=b.uuid AND s.trip_id=b.trip_id AND s.deleted_at IS NULL
                    WHERE b.trip_id=? AND b.deleted_at IS NULL ORDER BY b.start_at,b.uuid
                    """, arguments: [trip])
            return rows.map { r in
                Reservation(
                    id: r["uuid"], category: r["type"], name: r["provider"] ?? "", start: r["start_at"] ?? "",
                    end: r["end_at"] ?? "", reference: r["reference"], origin: r["origin_place_id"],
                    destination: r["destination_place_id"])
            }
        }
    }
    static func checkBooking(_ db: Database, trip: String, proposal p: Proposal) throws {
        for (i, h) in [p.origin, p.destination].enumerated() {
            guard let h else { continue }
            if let id = h.placeId {
                let place = try Place.fetchOne(
                    db, sql: "SELECT * FROM places WHERE uuid=? AND \(active)", arguments: [id])
                try require(place?.city == h.city && place?.name == h.name, "订单引用的地点与城市或名称不符")
            }
            if p.schedule == true {
                let date = String((i == 0 ? p.start! : p.end!).prefix(10))
                guard
                    let day = try String.fetchOne(
                        db, sql: "SELECT uuid FROM trip_days WHERE trip_id=? AND date=? AND \(active)",
                        arguments: [trip, date])
                else { throw TripError("订单日期 \(date) 超出旅行范围") }
                if let anchor = h.beforeId {
                    try require(try ordered(db, day: day).contains { $0.id == anchor }, "订单插入位置已变化")
                }
            }
        }
    }
    static func acceptBooking(_ db: Database, trip: String, proposal p: Proposal, choice: Decision, source: String)
        throws -> String
    {
        let type = p.category!
        let name = p.name!
        let start = p.start!
        let end = p.end!
        let reference = p.reference?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hash = try fingerprint(type, name, start, end, reference)
        if let existing = try String.fetchOne(
            db,
            sql:
                "SELECT uuid FROM bookings WHERE trip_id=? AND \(active) AND (source_fingerprint=? OR (type=? AND provider=? AND start_at=? AND end_at=? AND coalesce(reference,'')=?))",
            arguments: [trip, hash, type, name, start, end, reference])
        {
            throw TripError("订单 \(name) 已存在，请在预订中快速添加（\(existing.prefix(6))）")
        }
        let id = freshID()
        var ends = [String?](repeating: nil, count: 2)
        let endpoints = [p.origin, p.destination]
        for (i, endpoint) in endpoints.enumerated() {
            guard let h = endpoint else { continue }
            let matches = try Place.fetchAll(
                db, sql: "SELECT * FROM places WHERE name=? AND city=? AND \(active)", arguments: [h.name, h.city]
            )
            .filter { (h.address ?? "").isEmpty || $0.address == h.address }
            let match = h.placeId ?? (matches.count == 1 ? matches[0].id : nil)
            try require(match != nil || matches.isEmpty, "同城有多个「\(h.name)」，请核对具体分店或航站楼")
            let place = try addPlace(
                db, trip: trip, name: h.name, city: h.city, category: type == "hotel" ? "住宿" : "交通",
                address: h.address ?? "", point: choice.endpointLocations[i], merge: match, source: p.url ?? source)
            ends[i] = place
        }
        try db.execute(
            sql:
                "INSERT INTO bookings(uuid,device_id,trip_id,type,provider,reference,start_at,end_at,source_fingerprint,status) VALUES(?,\(device),?,?,?,?,?,?,?,?)",
            arguments: [id, trip, type, name, p.reference, start, end, hash, p.origin == nil ? "draft" : "confirmed"])
        if let origin = ends[0] {
            let destination = type == "hotel" ? origin : ends[1]
            try db.execute(
                sql:
                    "INSERT INTO booking_segments(uuid,device_id,trip_id,booking_id,origin_place_id,destination_place_id,departure_time,arrival_time) VALUES(?,\(device),?,?,?,?,?,?)",
                arguments: [freshID(), trip, id, origin, destination, start, end])
        }
        if p.schedule == true {
            for (side, place) in ends.enumerated() {
                guard let place else { continue }
                let when = side == 0 ? start : end
                let date = String(when.prefix(10))
                guard
                    let day = try String.fetchOne(
                        db, sql: "SELECT uuid FROM trip_days WHERE trip_id=? AND date=? AND \(active)",
                        arguments: [trip, date])
                else { throw TripError("订单日期超出旅行范围") }
                let parts = when.dropFirst(11).prefix(5).split(separator: ":").compactMap { Int($0) }
                let fixed = type == "hotel" ? nil : parts[0] * 60 + parts[1]
                let current = try ordered(db, day: day)
                if let row = current.first(where: {
                    $0.placeId == place && $0.bookingId == nil && $0.fixedMinute == fixed
                }) {
                    try db.execute(
                        sql: "UPDATE itinerary_items SET booking_id=?,origin_type=?,\(stamp) WHERE uuid=?",
                        arguments: [id, "booking\(side)", row.id])
                } else {
                    let before =
                        endpoints[side]?.beforeId
                        ?? (type == "hotel" ? nil : current.first { ($0.fixedMinute ?? -1) > (fixed ?? 0) }?.id)
                    _ = try insert(
                        db, trip: trip, day: day, place: place, before: before, duration: type == "hotel" ? 30 : 15,
                        mode: .walk, fixed: fixed, booking: id, side: side)
                }
            }
        }
        return id
    }
    private static func fingerprint(_ type: String, _ name: String, _ start: String, _ end: String, _ reference: String)
        throws -> String
    {
        Codec.hash(try Codec.data([type, name, start, end, reference]))
    }
    package func addTickets(_ state: TravelState, _ suggestions: [QuickStop], after: String? = nil, first: Bool = false)
        throws
    {
        try require(!suggestions.isEmpty && Set(suggestions.map(\.id)).count == suggestions.count, "请选择未加入的订单地点")
        var arranged = [String: [FieldStop]]()
        var anchors = [String: String]()
        var updates = [(String, FieldValue, String?, String?)]()
        for s in suggestions {
            try require(state.suggestions(s.day).contains(s) && !s.added(in: state), "订单地点已加入或订单已变化")
            var rows = arranged[s.day] ?? state.itinerary(s.day)
            let anchor = anchors[s.day] ?? after
            var index = first ? 0 : rows.count
            if let anchor {
                guard let at = rows.firstIndex(where: { $0.id == anchor }) else { throw TripError("插入位置已变化") }
                index = at + 1
            }
            let rank = try Rank.between(
                index > 0 ? rows[index - 1].rank : nil, index < rows.count ? rows[index].rank : nil)
            var row = FieldStop(
                day: s.day, title: s.place.name, address: s.place.address, point: s.place.point, rank: rank)
            row.placeRef = s.place.id
            row.ticket = s.id
            var options = StopChanges(row)
            options.duration = s.fixed == nil ? 30 : 15
            options.fixed = s.fixed
            options.note = s.label + " · " + s.clock
            row.changes = options
            rows.insert(row, at: index)
            arranged[s.day] = rows
            anchors[s.day] = row.id
            updates.append(("add/" + row.id, .addition(row), s.day, row.id))
        }
        try transact(state, updates: updates)
    }
}
extension Store {
    package func scheduleOrders(_ state: TravelState, stops: [QuickStop]) throws {
        try require(!agent && !stops.isEmpty && Set(stops.map(\.id)).count == stops.count, "请选择订单地点")
        let me = try deviceID
        try require(state.plan.writer == me, "请在规划端添加")
        try main.write { db in
            let revision =
                try Int64.fetchOne(db, sql: "SELECT max(seq) FROM change_log WHERE entity NOT LIKE 'journey/%'") ?? 0
            try require(revision == state.plan.revision, "行程已更新，请刷新")
            for s in stops {
                try require(state.suggestions(s.day).contains(s) && !s.added(in: state), "订单地点已加入")
                let current = try Self.ordered(db, day: s.day)
                try require(
                    !current.contains { $0.bookingId == s.booking && $0.originType == "booking\(s.side)" }, "原计划已包含该站")
                let before = s.fixed.flatMap { m in current.first { ($0.fixedMinute ?? -1) > m }?.id }
                _ = try Self.insert(
                    db, trip: state.plan.id, day: s.day, place: s.place.id, before: before,
                    duration: s.fixed == nil ? 30 : 15, mode: .walk, fixed: s.fixed, booking: s.booking, side: s.side)
            }
        }
    }
}
extension Stop {
    package func bookedFrom(_ previous: Stop) -> Bool {
        bookingId != nil && bookingId == previous.bookingId && originType == "booking1"
            && previous.originType == "booking0" && fixedMinute != nil && previous.fixedMinute != nil
    }
}
extension FieldStop {
    package func bookedFrom(_ previous: FieldStop) -> Bool {
        guard let ticket, ticket.hasSuffix("/1"), let earlier = previous.ticket else { return false }
        return earlier == String(ticket.dropLast()) + "0" && fixed != nil && previous.fixed != nil
    }
}
