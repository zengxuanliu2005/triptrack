import CryptoKit
import Foundation
import GRDB

package enum Codec {
    package static func data<T: Encodable>(_ item: T) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(item)
    }
    package static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func text<T: Encodable>(_ x: T) throws -> String { String(decoding: try data(x), as: UTF8.self) }
}
package struct PublishedPlan: Codable {
    package let trip: Trip
    package let days: [Day]
    package let places: [Place]
    package let members: [Member]
    package let stops: [Stop]
    package var reservations: [Reservation]? = nil
    package var id: String { trip.id }
    package var revision: Int64
    package var writer: String
    package var generation: String
    package static func newestFirst(_ a: PublishedPlan, _ b: PublishedPlan) -> Bool {
        let startA = a.trip.startDate ?? ""
        let startB = b.trip.startDate ?? ""
        if startA != startB { return startA > startB }
        let endA = a.trip.endDate ?? ""
        let endB = b.trip.endDate ?? ""
        if endA != endB { return endA > endB }
        return (a.trip.name, a.id) < (b.trip.name, b.id)
    }
    package func localDay(_ now: Date = Date()) -> Day? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        for day in days {
            f.timeZone = TimeZone(identifier: day.timezone)
            if f.string(from: now) == day.date { return day }
        }
        guard let last = days.last else { return nil }
        return f.string(from: now) > last.date ? last : days.first
    }
    package func planned(_ day: String) -> [Stop] {
        stops.filter { $0.dayId == day }.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }
    func validate() throws {
        try require(
            revision > 0 && days.count <= 366 && stops.count <= 50000 && members.count <= 100 && !members.isEmpty,
            "快照规模或版本无效")
        for ids in [[id, writer], [generation], days.map(\.id), stops.map(\.id), places.map(\.id), members.map(\.id)] {
            try require(Set(ids).count == ids.count && ids.allSatisfy { UUID(uuidString: $0) != nil }, "快照中有重复或无效编号")
        }
        let dayIDs = Set(days.map(\.id))
        let placeIDs = Set(places.map(\.id))
        let dates = try Dates.strings(trip.startDate ?? "", trip.endDate ?? "")
        try require(
            dates == days.map(\.date)
                && days.allSatisfy {
                    $0.tripId == id && (0..<1440).contains($0.startMinute) && TimeZone(identifier: $0.timezone) != nil
                }, "日期信息损坏")
        try require(places.allSatisfy { !$0.verified || $0.point != nil }, "地点坐标损坏")
        for p in places { if let lines = p.highlights { try Place.checkHighlights(lines) } }
        let orders = reservations ?? []
        let orderIDs = Set(orders.map(\.id))
        try require(orderIDs.count == orders.count, "订单重复")
        for order in orders {
            try require(
                UUID(uuidString: order.id) != nil
                    && [order.origin, order.destination].compactMap { $0 }.allSatisfy { placeIDs.contains($0) },
                "预订地点引用无效")
        }
        for s in stops {
            if let id = s.bookingId { try require(orderIDs.contains(id), "缺少对应订单") }
            try require(
                s.tripId == id && dayIDs.contains(s.dayId) && placeIDs.contains(s.placeId) && s.syncVersion > 0
                    && (1...1440).contains(s.plannedDuration) && (0..<1440).contains(s.fixedMinute ?? 0)
                    && (0...1440).contains(s.manualMinutes ?? 0) && !s.position.isEmpty && s.position.utf8.count <= 128
                    && s.position.utf8.allSatisfy { Rank.digits.contains($0) }, "行程引用或时间损坏")
        }
    }
}
package struct FieldStop: Codable, Hashable, Identifiable {
    package let id: String
    package let day: String
    package let title: String
    package let address: String
    package let point: Point?
    package var rank: String
    package let planned: Stop?
    package var changes: StopChanges?
    package var withdrawn: Bool?
    package var parked: Bool?
    package var placeRef: String?
    package var ticket: String?
    package var minutes: Int { changes?.duration ?? planned?.plannedDuration ?? 60 }
    package var fixed: Int? {
        if let changes { return changes.fixed }
        return planned?.fixedMinute
    }
    package var memo: String { changes?.note ?? planned?.note ?? "" }
    package var mode: Mode { changes?.mode ?? planned?.transport ?? .walk }
    package var label: String { "停留 \(minutes) 分钟" }
    package init(
        id: String = UUID().uuidString, day: String, title: String, address: String = "", point: Point? = nil,
        rank: String = "V", planned: Stop? = nil
    ) {
        self.id = id
        self.day = day
        self.title = title
        self.address = address
        self.point = point
        self.rank = rank
        self.planned = planned
        if let b = planned?.bookingId { ticket = b + (planned?.originType == "booking1" ? "/1" : "/0") }
    }
}
package struct Visit: Codable, Equatable {
    package enum Status: String, Codable { case arrived, done, skipped }
    package let state: Status
    package let arrival: Date?
    package let departure: Date?
    package let reason: String
    package let original: FieldStop
}
package enum FieldValue: Codable {
    case favorite(Place)
    case visit(Visit)
    case addition(FieldStop)
    case replacement(FieldStop)
    case position(String)
    case note(JournalNote)
    case bill(Bill)
    case budget(TripBudget)
    case removed
    package var summary: String {
        switch self {
        case .favorite(let p): return "收藏 " + p.name
        case .bill(let b):
            return b.kind.rawValue + " · " + Money.show(b.amount, b.currency) + " · " + b.label + " "
                + (b.leg?.title ?? "") + " " + b.memo
        case .budget(let b): return "预算 · " + Money.show(b.minor, b.currency)
        case .note(let n): return "记录 · \(n.text.prefix(80)) · \(n.photos.count) 张 · \(n.rating) 星"
        case .visit(let v):
            return v.original.title + " · "
                + (v.state == .done ? "已完成" : v.state == .skipped ? "已跳过 " + v.reason : "已到达")
        case .addition(let s): return "加站 · " + s.title
        case .replacement(let s): return (s.parked == true ? "移回想去 " : s.withdrawn == true ? "删除 " : "编辑 ") + s.title
        case .position: return "调整顺序"
        case .removed: return "撤销或移除"
        }
    }
}
package struct FieldEvent: Codable, Identifiable {
    package let id, device, trip, generation: String
    package let seq: Int
    package let key: String
    package let parents: [String]
    package let day: String?
    package let station: String?
    package let base: String?
    package let time: Date
    package let value: FieldValue
    var group: String? = nil
    var groupSize: Int? = nil
    func check() throws {
        try require(
            [id, device, trip, generation].allSatisfy { UUID(uuidString: $0) != nil } && (1...100_000_000).contains(seq)
                && key.count < 160 && parents.count < 100 && !parents.contains(id), "无效或损坏的变更")
        try require(parents.allSatisfy { UUID(uuidString: $0) != nil } && Set(parents).count == parents.count, "无效的父版本")
        for ref in [day, station].compactMap({ $0 }) { try require(UUID(uuidString: ref) != nil, "无效行程引用") }
        if group != nil || groupSize != nil {
            try require(UUID(uuidString: group ?? "") != nil && (2...100000).contains(groupSize ?? 0), "变更组无效")
        }
        switch value {
        case .favorite(let p):
            try p.validateFavorite()
            try require(key == "favorite/" + p.id && day == nil && station == nil, "收藏编号无效")
        case .bill(let b):
            try require(key == "bill/" + b.id, "账单索引错误")
            try b.validate()
            if b.leg != nil { try require(day != nil && station == nil, "车费不能同时绑定地点") }
        case .budget(let b):
            try require(key == "budget", "预算索引错误")
            try b.validate()
        case .note(let n):
            try require(key == "note/" + n.id, "错误的记录编号")
            try n.validate()
        case .visit(let v):
            try require(
                key == "visit/" + v.original.id && station == v.original.id && day == v.original.day
                    && v.reason.count <= 500, "打卡关联错误")
        case .addition(let s), .replacement(let s):
            try s.changes?.check()
            let kind: String
            if case .addition = value { kind = "add" } else { kind = "replace" }
            try require(
                key == kind + "/" + s.id && station == s.id && day == s.day && !s.title.isEmpty && s.title.count <= 500
                    && s.point?.valid != false && Self.validRank(s.rank), "临时地点无效")
        case .position(let rank):
            try require(key == "order/" + (station ?? "") && day != nil && Self.validRank(rank), "排序无效")
        case .removed: try require(!parents.isEmpty, "撤销缺少原操作")
        }
    }
    static func validRank(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 128 && value.last != "0"
            && value.utf8.allSatisfy { Rank.digits.contains($0) }
    }
}
package struct TravelState {
    package let plan: PublishedPlan
    package var events: [FieldEvent]
    package var heads = [String: [FieldEvent]]()
    package var clock = [String: Int]()
    package init(plan: PublishedPlan, events: [FieldEvent] = []) {
        self.plan = plan
        self.events = events.filter { $0.trip == plan.id && $0.generation == plan.generation }
        let superseded = Set(self.events.flatMap(\.parents))
        for e in self.events {
            clock[e.device] = max(clock[e.device] ?? 0, e.seq)
            if !superseded.contains(e.id) { heads[e.key, default: []].append(e) }
        }
        for k in heads.keys where heads[k]!.count > 1 { heads[k]?.sort { $0.id < $1.id } }
    }
    package func current(_ key: String) -> FieldValue? { heads[key]?.first?.value }
    package func visit(_ id: String) -> Visit? {
        guard case .visit(let v) = current("visit/" + id) else { return nil }
        return v
    }
    package var activeEvents: [FieldEvent] { heads.values.compactMap { $0.first }.sorted { $0.time > $1.time } }
    package func original(_ id: String) -> FieldStop? {
        guard let stop = plan.stops.first(where: { $0.id == id }),
            let place = plan.places.first(where: { $0.id == stop.placeId })
        else { return nil }
        return FieldStop(
            id: id, day: stop.dayId, title: place.name, address: place.address, point: place.point, rank: stop.position,
            planned: stop)
    }
    package func stop(_ id: String) -> FieldStop? {
        var result = original(id)
        if case .addition(let item) = current("add/" + id) { result = item }
        guard var s = result else { return nil }
        if case .replacement(let replacement) = current("replace/" + id) {
            let originalRank = s.rank
            s = replacement
            if replacement.changes == nil { s.rank = originalRank }
        }
        if case .position(let r) = current("order/" + id) { s.rank = r }
        return s
    }
    package func itinerary(_ day: String) -> [FieldStop] {
        var ids = Set(plan.stops.filter { $0.dayId == day }.map(\.id))
        for edits in heads.values {
            switch edits.first?.value {
            case .addition(let s), .replacement(let s):
                if s.day == day { ids.insert(s.id) }
            default: break
            }
        }
        return ids.compactMap { stop($0) }.filter { $0.day == day && $0.withdrawn != true && $0.parked != true }.sorted
        {
            ($0.rank, $0.id) < ($1.rank, $1.id)
        }
    }
    func baseline(key: String, day: String?, station: String?) -> String? {
        guard let id = station, !key.hasPrefix("add/") else { return nil }
        if key.hasPrefix("order/"), let day {
            return Codec.hash(Data(plan.planned(day).map { $0.id + "@" + $0.position }.joined(separator: "|").utf8))
        }
        if let s = plan.stops.first(where: { $0.id == id }) { return s.dayId + "/" + s.placeId }
        return heads["add/" + id] != nil ? "temporary" : "missing"
    }
    package var conflicts: [String] {
        heads.compactMap { k, v in
            if v.count > 1 { return k }
            guard let e = v.first, let base = e.base else { return nil }
            if case .removed = e.value { return nil }
            return base == baseline(key: k, day: e.day, station: e.station) ? nil : k
        }.sorted()
    }
}
extension Store {
    package var deviceID: String {
        get throws {
            try main.read { db in
                guard let id = try String.fetchOne(db, sql: "SELECT id FROM local_device") else {
                    throw TripError("设备标识缺失")
                }
                return id
            }
        }
    }
    package func plan(_ trip: String) throws -> PublishedPlan {
        let id = try deviceID
        guard let t = try trips().first(where: { $0.id == trip }) else { throw TripError("请先选择旅行") }
        let d = try days(trip)
        let rev = try main.read {
            try Int64.fetchOne($0, sql: "SELECT max(seq) FROM change_log WHERE entity NOT LIKE 'journey/%'") ?? 0
        }
        let orders = try reservations(trip)
        return try PublishedPlan(
            trip: t, days: d, places: places(trip), members: members(trip), stops: d.flatMap { try stops(day: $0.id) },
            reservations: orders.isEmpty ? nil : orders, revision: rev, writer: id, generation: trip)
    }
    package func localPlans() throws -> [PublishedPlan] {
        try main.read { db in
            try Data.fetchAll(db, sql: "SELECT body FROM journey_meta WHERE key LIKE 'plan/%' ORDER BY rowid DESC").map
            { try JSONDecoder().decode(PublishedPlan.self, from: $0) }
        }
    }
    package func meta<T: Decodable>(_ key: String, _ type: T.Type) throws -> T? {
        try main.read { db in
            guard let data = try Data.fetchOne(db, sql: "SELECT body FROM journey_meta WHERE key=?", arguments: [key])
            else { return nil }
            return try JSONDecoder().decode(type, from: data)
        }
    }
    package func saveMeta<T: Encodable>(_ key: String, _ item: T) throws {
        let data = try Codec.data(item)
        try main.write {
            try $0.execute(
                sql: "INSERT INTO journey_meta(key,body) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET body=excluded.body",
                arguments: [key, data])
        }
    }
    package func install(_ plan: PublishedPlan) throws {
        try plan.validate()
        if let old = try meta("plan/" + plan.id, PublishedPlan.self) {
            try require(
                old.writer == plan.writer && old.generation == plan.generation && plan.revision >= old.revision,
                "来源、世代或版本不匹配，已保留本地数据")
        }
        let previous = try meta("plan/" + plan.id, PublishedPlan.self)
        try main.write { db in
            try Self.remember(db, plan.places + (previous?.places ?? []))
            try db.execute(
                sql: "INSERT INTO journey_meta(key,body) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET body=excluded.body",
                arguments: ["plan/" + plan.id, try Codec.data(plan)])
        }
    }
    package func state(_ plan: PublishedPlan) throws -> TravelState {
        let records = try main.read { db in
            try String.fetchAll(
                db, sql: "SELECT payload FROM change_log WHERE entity=? ORDER BY seq",
                arguments: ["journey/" + plan.id + "/" + plan.generation])
        }
        return try TravelState(
            plan: plan, events: records.map { try JSONDecoder().decode(FieldEvent.self, from: Data($0.utf8)) })
    }
    static func append(_ db: Database, _ event: FieldEvent) throws {
        try event.check()
        if case .favorite(let place) = event.value { try Self.remember(db, [place]) }
        try db.execute(
            sql: """
                INSERT INTO change_log(op_id,device_id,entity,record_id,base_version,sync_version,operation,updated_at,payload)
                VALUES(?,?,?,?,?,?,?, ?,?)
                """,
            arguments: [
                event.id, event.device, "journey/" + event.trip + "/" + event.generation, event.key, event.seq - 1,
                event.seq, "field", ISO8601DateFormatter().string(from: event.time), try Codec.text(event),
            ])
    }
    @discardableResult package func save(
        _ state: TravelState, key: String, value: FieldValue, day: String? = nil, station: String? = nil,
        resolve: Bool = false
    ) throws -> FieldEvent {
        try transact(state, updates: [(key, value, day, station)], resolve: resolve)[0]
    }
    @discardableResult func transact(
        _ state: TravelState, updates: [(String, FieldValue, String?, String?)], resolve: Bool = false,
        undo: String? = nil
    ) throws -> [FieldEvent] {
        try require(!agent && !updates.isEmpty && Set(updates.map { $0.0 }).count == updates.count, "无效的操作")
        let device = try deviceID
        let group = updates.count > 1 ? freshID() : nil
        let conflicts = Set(state.conflicts)
        let batch = try updates.enumerated().map { i, change -> FieldEvent in
            let (key, value, day, station) = change
            let parents = state.heads[key]?.map(\.id) ?? []
            if !resolve { try require(!conflicts.contains(key), "这个字段有冲突，请先在 Mac 处理") }
            let next = (state.clock[device] ?? 0) + 1 + i
            let event = FieldEvent(
                id: freshID(), device: device, trip: state.plan.id, generation: state.plan.generation, seq: next,
                key: key,
                parents: parents, day: day, station: station,
                base: state.baseline(key: key, day: day, station: station),
                time: Date(), value: value, group: group, groupSize: group == nil ? nil : updates.count)
            return event
        }
        try main.write { db in
            let channel = "journey/" + state.plan.id + "/" + state.plan.generation
            let n =
                try Int.fetchOne(db, sql: "SELECT count(*) FROM change_log WHERE entity=?", arguments: [channel]) ?? 0
            try require(n == state.events.count, "行程已更新，请刷新重试")
            for event in batch { try Self.append(db, event) }
            if !resolve { try Self.track(db, state, batch, undo: undo) }
        }
        return batch
    }
    package func mark(
        _ state: TravelState, _ stop: FieldStop, _ status: Visit.Status?, reason: String = "", at: Date = Date()
    ) throws {
        let old = state.visit(stop.id)
        let visit = status.map {
            Visit(
                state: $0, arrival: $0 == .skipped ? nil : (old?.arrival ?? at), departure: $0 == .done ? at : nil,
                reason: reason, original: stop)
        }
        try save(
            state, key: "visit/" + stop.id, value: visit.map(FieldValue.visit) ?? .removed, day: stop.day,
            station: stop.id)
    }
    package func add(
        _ state: TravelState, day: String, title: String, place: Place? = nil, after: String? = nil, first: Bool = false
    ) throws {
        try require(state.plan.days.contains { $0.id == day }, "请选择有效日期")
        let items = state.itinerary(day)
        if let after { try require(items.contains { $0.id == after }, "插入位置已变化") }
        let index = first ? 0 : (after.flatMap { a in items.firstIndex { $0.id == a }.map { $0 + 1 } } ?? items.count)
        if let place,
            let parked = state.activeEvents.compactMap({ e -> FieldStop? in
                guard case .replacement(let row) = e.value, row.parked == true, place.matches(row) else { return nil }
                return state.stop(row.id)
            }).first
        {
            try moveStop(state, parked, day: day, index: index)
            return
        }
        let rank = try Rank.between(
            index > 0 ? items[index - 1].rank : nil, index < items.count ? items[index].rank : nil)
        var stop = FieldStop(
            day: day, title: try clean(title), address: place?.address ?? "", point: place?.point, rank: rank)
        stop.placeRef = place?.id
        try save(state, key: "add/" + stop.id, value: .addition(stop), day: day, station: stop.id)
    }
    package func replace(_ state: TravelState, _ item: FieldStop, with place: Place) throws {
        try require(state.visit(item.id) == nil, "只能替换未执行的站点")
        var s = FieldStop(
            id: item.id, day: item.day, title: place.name, address: place.address, point: place.point, rank: item.rank,
            planned: item.planned)
        s.placeRef = place.id
        try save(state, key: "replace/" + item.id, value: .replacement(s), day: s.day, station: s.id)
    }
    package func shift(_ state: TravelState, _ item: FieldStop, by offset: Int) throws {
        var items = state.itinerary(item.day)
        guard let old = items.firstIndex(where: { $0.id == item.id }) else { throw TripError("待移动地点不存在") }
        let dest = old + offset
        try require(items.indices.contains(dest), "移动位置超出当天范围")
        items.remove(at: old)
        let rank = try Rank.between(dest > 0 ? items[dest - 1].rank : nil, dest < items.count ? items[dest].rank : nil)
        try save(state, key: "order/" + item.id, value: .position(rank), day: item.day, station: item.id)
    }
}
