import Foundation
import GRDB

extension Place {
    package static func favorite(name: String, city: String, category: String, address: String, point: Point?) throws
        -> Place
    {
        let result = Place(
            uuid: freshID(), name: try clean(name), city: try clean(city), category: try clean(category, 40),
            address: try clean(address, 500, optional: true), latitude: point?.latitude, longitude: point?.longitude,
            coordinateSystem: point?.system, coordinateSource: point?.source, verified: point != nil)
        try result.validateFavorite()
        return result
    }
    static func checkHighlights(_ items: [String]) throws {
        try require((1...3).contains(items.count) && Set(items).count == items.count, "每个地点提供一到三条不同特点")
        for text in items {
            _ = try clean(text, 30)
            try require(!text.contains("\n") && !text.contains("\r"), "特点不能换行")
        }
    }
    func validateFavorite() throws {
        if let highlights { try Self.checkHighlights(highlights) }
        try require(UUID(uuidString: id) != nil && (!verified || point != nil), "收藏信息无效")
        _ = try clean(name, 500)
        _ = try clean(city, 160)
        _ = try clean(category, 40)
        _ = try clean(address, 500, optional: true)
    }
    package var layer: String {
        switch category {
        case "餐馆", "餐饮", "餐厅", "小吃", "美食": return "美食"
        case "酒店", "民宿", "住宿": return "住宿"
        case "景区", "打卡点", "景点": return "景点"
        case "咖啡店", "咖啡馆", "咖啡": return "咖啡"
        default: return category
        }
    }
    package func matches(_ row: FieldStop) -> Bool {
        if row.placeRef == id { return true }
        if row.placeRef == nil && row.planned?.placeId == id && row.title == name && row.point == point { return true }
        guard row.title == name, let a = point, let b = row.point else { return false }
        return a.system == b.system && abs(a.latitude - b.latitude) < 0.00001
            && abs(a.longitude - b.longitude) < 0.00001
    }
}

package struct MapWindow: Equatable {
    package let lat, lon, height, width: Double
    package init(lat: Double, lon: Double, height: Double, width: Double) {
        self.lat = lat
        self.lon = lon
        self.height = height
        self.width = width
    }
    package func contains(_ latitude: Double, _ longitude: Double, margin: Double = 0) -> Bool {
        let dx = abs(longitude - lon)
        return abs(latitude - lat) <= height / 2 + margin && min(dx, 360 - dx) <= width / 2 + margin
    }
    package func candidates(_ all: [Place], categories: Set<String>, excluding rows: [FieldStop]) -> [Place] {
        all.filter { p in
            guard categories.contains(p.layer), let c = p.point, !rows.contains(where: p.matches) else { return false }
            // A rough pre-filter only. GCJ points are independently located on MapKit
            // and clipped to the actual viewport again before a pin can appear.
            return contains(c.latitude, c.longitude, margin: c.system == "GCJ02" ? 0.025 : 0)
        }
    }
}

extension Store {
    static func saveHighlights(_ db: Database, place: String, highlights: [String]) throws {
        try Place.checkHighlights(highlights)
        try db.execute(
            sql: "INSERT INTO journey_meta(key,body) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET body=excluded.body",
            arguments: ["highlights/" + place, try Codec.data(highlights)])
    }
    // A place survives replacement of its trip snapshot. Never copy other trips'
    // notes, visits or financial details into the shared place library.
    static func remember(_ db: Database, _ places: [Place]) throws {
        guard !places.isEmpty else { return }
        let statement = try db.makeStatement(
            sql: """
                INSERT INTO places(uuid,device_id,name,city,category,address,latitude,longitude,coordinate_system,coordinate_source,verified)
                VALUES(?,\(device),?,?,?,?,?,?,?,?,?)
                ON CONFLICT(uuid) DO NOTHING
                """)
        for p in places {
            let c = p.point
            try statement.execute(arguments: [
                p.id, p.name, p.city, p.category, p.address, c?.latitude, c?.longitude, c?.system, c?.source, c != nil,
            ])
        }
    }
    package func favorites(_ plans: [PublishedPlan]) throws -> [Place] {
        var byID = Dictionary(uniqueKeysWithValues: try places().map { ($0.id, $0) })
        for plan in plans.sorted(by: { $0.revision < $1.revision }) {
            for p in plan.places { byID[p.id] = p }
        }
        for writer in Set(plans.map(\.writer)).sorted() {
            if let packet = try meta("library/" + writer, LibraryPacket.self) {
                let newer = Set(
                    plans.filter { $0.writer == writer && $0.revision > packet.revision }.flatMap {
                        $0.places.map(\.id)
                    })
                for p in packet.places where !newer.contains(p.id) { byID[p.id] = p }
            }
        }
        var seen = Set<String>()
        return byID.values.sorted { ($0.city, $0.name, $0.id) < ($1.city, $1.name, $1.id) }.filter { p in
            let loc =
                p.point.map { "\($0.system)/\($0.latitude)/\($0.longitude)" } ?? (p.address.isEmpty ? p.id : p.address)
            return seen.insert([p.city, p.name, loc].joined(separator: "\u{1f}")).inserted
        }
    }
    package func collect(_ state: TravelState, place: Place) throws {
        try save(state, key: "favorite/" + place.id, value: .favorite(place))
    }
    package func park(_ state: TravelState, _ item: FieldStop) throws {
        guard let day = state.plan.days.first(where: { $0.id == item.day }), state.itinerary(item.day).contains(item)
        else { throw TripError("途经点已变化") }
        let library = try favorites([state.plan])
        let existing = library.first { $0.matches(item) }
        let place =
            try existing
            ?? Place.favorite(
                name: item.title, city: day.city, category: "其他", address: item.address, point: item.point)
        var kept = item
        kept.parked = true
        kept.placeRef = place.id
        var updates: [(String, FieldValue, String?, String?)] = [
            ("replace/" + item.id, .replacement(kept), item.day, item.id)
        ]
        if !state.plan.places.contains(where: { $0.id == place.id }) && state.current("favorite/" + place.id) == nil {
            updates.append(("favorite/" + place.id, .favorite(place), nil, nil))
        }
        try transact(state, updates: updates)
    }
    package func moveStop(_ state: TravelState, _ item: FieldStop, day: String, index: Int) throws {
        if item.day == day && item.parked != true {
            let rows = state.itinerary(day)
            guard let old = rows.firstIndex(of: item), rows.indices.contains(index) else { throw TripError("位置已变化") }
            if old != index { try shift(state, item, by: index - old) }
        } else {
            try editStop(state, item, title: item.title, day: day, index: index, changes: StopChanges(item))
        }
    }
    package func undoMove(_ current: TravelState, previous: TravelState, item: FieldStop) throws {
        try require(
            previous.plan.id == current.plan.id && previous.plan.revision == current.plan.revision
                && previous.stop(item.id) == item, "旅行已变化")
        let keys = ["order/" + item.id, "replace/" + item.id]
        let updates: [(String, FieldValue, String?, String?)] = keys.compactMap { key in
            guard current.heads[key]?.first?.id != previous.heads[key]?.first?.id else { return nil }
            return (key, previous.current(key) ?? .removed, item.day, item.id)
        }
        let suffix = Array(current.events.dropFirst(previous.events.count))
        try require(
            !updates.isEmpty && suffix.count <= 2
                && suffix.allSatisfy { keys.contains($0.key) || $0.key.hasPrefix("favorite/") }, "行程已更新，无法撤销")
        try transact(current, updates: updates)
    }
}

/// Separate, explicit place-only exchange. A normal trip publication does
/// not disclose favorites saved on unrelated trips.
private struct LibraryPacket: Codable {
    let owner: String
    let revision: Int64
    let places: [Place]
}
extension Store {
    package func exchangeLibrary(for plan: PublishedPlan, publish: Bool, cloud: any ArchiveTransport) async throws
        -> Int
    {
        try require(!agent && UUID(uuidString: plan.writer) != nil, "收藏来源无效")
        let key = "tt1_library_" + plan.writer + ".json"
        if publish {
            try require(try deviceID == plan.writer, "只能从规划 Mac 发布")
            let items = try places()
            try require(!items.isEmpty && items.count <= 50000, "收藏为空或超过上限")
            let data = try TravelFile.wrap(LibraryPacket(owner: plan.writer, revision: plan.revision, places: items))
            try await JourneySync.checkedPut(key, data, cloud)
            return items.count
        }
        let packet = try TravelFile.read(await cloud.fetch(key), LibraryPacket.self)
        try require(
            packet.owner == plan.writer && packet.revision > 0 && packet.places.count <= 50000
                && Set(packet.places.map(\.id)).count == packet.places.count, "收藏文件无效")
        for p in packet.places { try p.validateFavorite() }
        let id = "library/" + packet.owner
        if let old = try meta(id, LibraryPacket.self) {
            try require(old.revision <= packet.revision, "云端收藏版本过旧")
        }
        try await main.write { db in
            try Self.remember(db, packet.places)
            try db.execute(
                sql: "INSERT INTO journey_meta(key,body) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET body=excluded.body",
                arguments: [id, try Codec.data(packet)])
        }
        return packet.places.count
    }
}
