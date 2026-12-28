import Foundation
import GRDB

package struct PlanPreview {
    package let original: PublishedPlan
    package let proposed: PublishedPlan
    package let decisions: [Decision]
    package let rows: [ReviewItem]
    package func changed(_ day: String) -> Bool { original.planned(day) != proposed.planned(day) }
}
extension Store {
    package func preview(_ selection: [Decision], items: [ReviewItem]) throws -> PlanPreview {
        guard let id = items.first?.tripId, let batch = items.first?.batchId else { throw TripError("没有可预览的提案") }
        try require(items.allSatisfy { $0.tripId == id && $0.batchId == batch }, "不能混用不同旅行或方案")
        let trial = try Store(previewOf: self)
        let original = try trial.plan(id)
        if !selection.isEmpty { try trial.decide(selection, preview: items, expectedRevision: original.revision) }
        return try PlanPreview(original: original, proposed: trial.plan(id), decisions: selection, rows: items)
    }
    package func adopt(_ draft: PlanPreview) throws {
        try require(!agent, "只能从 Mac 审核")
        try decide(draft.decisions, preview: draft.rows, expectedRevision: draft.original.revision)
    }
    /// One transaction in staging. Identical retries return the same batch;
    /// reusing an id with different content is forbidden.
    package func submitPlan(trip: String, title: String, request: String, items: [Proposal]) throws -> Batch {
        let name = try clean(title, 250)
        let token = try clean(request, 128)
        try require((1...200).contains(items.count), "每份方案应有 1 至 200 项")
        let bodies = try items.map { try $0.canonical() }
        try require(Set(bodies).count == bodies.count, "同一方案有完全相同的安排")
        return try staging.write { q in
            if let existing = try Batch.fetchOne(
                q, sql: "SELECT * FROM staging_batches WHERE request_id=?", arguments: [token])
            {
                let stored = try String.fetchAll(
                    q, sql: "SELECT payload FROM staging_items WHERE batch_id=? ORDER BY rowid",
                    arguments: [existing.id])
                try require(existing.tripId == trip && existing.sourceRef == name && stored == bodies, "提交编号已被其他方案使用")
                return existing
            }
            let id = freshID()
            try q.execute(
                sql:
                    "INSERT INTO staging_batches(uuid,device_id,trip_id,source_ref,status,request_id) VALUES(?,'local-agent',?,?,'submitted',?)",
                arguments: [id, trip, name, token])
            try main.read { db in
                for body in bodies {
                    let p = try Proposal.decode(Data(body.utf8))
                    try checkRef(p, trip: trip, db: db)
                    let hash = Codec.hash(Data(body.utf8))
                    try q.execute(
                        sql:
                            "INSERT INTO staging_items(uuid,device_id,batch_id,kind,payload,fingerprint) VALUES(?,'local-agent',?,?,?,?)",
                        arguments: [freshID(), id, p.kind, body, hash])
                }
            }
            return try batchIn(q, id)
        }
    }
    package func submitJSON(_ data: Data, trip: String, title: String, request: String) throws -> Batch {
        try require(data.count <= 1_000_000, "方案超过 1 MB")
        let raw = try JSONSerialization.jsonObject(with: data)
        let array = raw as? [Any] ?? [raw]
        let entries = try array.map { value -> Proposal in
            try require(value is [String: Any], "请输入地点、移动或预订对象")
            return try Proposal.decode(JSONSerialization.data(withJSONObject: value))
        }
        return try submitPlan(trip: trip, title: title, request: request, items: entries)
    }
}

// Earliest finish on a directed travel-time matrix, with visit durations,
// opening times, last departure windows, and optional fixed endpoints.
// A missing edge is unavailable. No geometric estimate fills a missing leg.
package struct RouteRequest: Codable {
    package struct Visit: Codable {
        package let id: String
        package let duration: Int
        package var earliest: Int?
        package var latestEnd: Int?
    }
    package let start: Int
    package let visits: [Visit]
    package let minutes: [[Int?]]
    package var first: String?
    package var last: String?
    package struct Schedule: Codable {
        package let order: [String]
        package let arrivals: [Int]
        package let finish: Int
        package let travel: Int
    }
    private struct Node {
        let end, travel, from: Int
    }
    package func solve() throws -> Schedule {
        let count = visits.count
        let ids = Set(visits.map(\.id))
        try require(
            (1...14).contains(count) && ids.count == count && (0..<1440).contains(start)
                && [first, last].compactMap { $0 }.allSatisfy { ids.contains($0) }, "每次排 1 到 14 个不同地点，检查首末站")
        try require(
            minutes.count == count
                && minutes.allSatisfy {
                    $0.count == count && $0.compactMap { $0 }.allSatisfy { (0...1440).contains($0) }
                }, "需要完整的路程时间矩阵，未知路段填 null")
        try require(
            visits.allSatisfy {
                !$0.id.isEmpty && $0.id.count <= 160 && (1...1440).contains($0.duration)
                    && (0...1440).contains($0.earliest ?? 0) && (0...1440).contains($0.latestEnd ?? 1440)
            }, "停留时长或时间窗无效")
        let all = (1 << count) - 1
        var table = [Node?](repeating: nil, count: (all + 1) * count)
        for mask in 1...all {
            for i in visits.indices where mask & (1 << i) != 0 {
                let v = visits[i]
                let rest = mask ^ (1 << i)
                if let first, (rest == 0) != (first == v.id) { continue }
                if let last, (mask == all) != (last == v.id) { continue }
                let index = mask * count + i
                func add(_ t: Int, _ travel: Int, _ previous: Int) {
                    let end = max(v.earliest ?? 0, t) + v.duration
                    guard end <= (v.latestEnd ?? 1440) else { return }
                    if let old = table[index], (old.end, old.travel) <= (end, travel) { return }
                    table[index] = Node(end: end, travel: travel, from: previous)
                }
                if rest == 0 {
                    add(start, 0, -1)
                    continue
                }
                for j in visits.indices where rest & (1 << j) != 0 {
                    guard let prev = table[rest * count + j], let cost = minutes[j][i] else { continue }
                    add(prev.end + cost, prev.travel + cost, j)
                }
            }
        }
        guard
            var cursor = visits.indices.filter({ table[all * count + $0] != nil }).min(by: { a, b in
                let x = table[all * count + a]!
                let y = table[all * count + b]!
                return (x.end, x.travel, a) < (y.end, y.travel, b)
            }), let result = table[all * count + cursor]
        else { throw TripError("没有能满足时间窗且路程已知的路线") }
        var order = [String]()
        var arrivals = [Int]()
        var mask = all
        while cursor >= 0 {
            let v = visits[cursor]
            let node = table[mask * count + cursor]!
            order.append(v.id)
            arrivals.append(node.end - v.duration)
            mask ^= 1 << cursor
            cursor = node.from
        }
        return Schedule(
            order: order.reversed(), arrivals: arrivals.reversed(), finish: result.end, travel: result.travel)
    }
}

package struct RouteFact: Codable, Equatable {
    package let from, to, source, mode: String
    package let minutes: Int
    package let meters: Int?
    package let checkedAt: Date
    private let a, b: Point
    package init?(from p: Place, to q: Place, mode: Mode, leg: Leg, checkedAt: Date = Date()) {
        guard let start = p.point, let end = q.point, start.system == end.system, p.id != q.id, leg.minutes > 0 else {
            return nil
        }
        self.from = p.id
        self.to = q.id
        self.source = start.system == "GCJ02" ? "AMap" : "MapKit"
        self.mode = mode.rawValue
        minutes = leg.minutes
        meters = leg.meters
        a = start
        b = end
        self.checkedAt = checkedAt
    }
    package func valid(_ places: [String: Place], now: Date) -> Bool {
        (0..<600).contains(now.timeIntervalSince(checkedAt)) && places[from]?.point == a && places[to]?.point == b
    }
}
extension Store {
    package func routeFacts(_ trip: String, now: Date = Date()) throws -> [RouteFact] {
        let values = try meta("route-preview/" + trip, [RouteFact].self) ?? []
        let map = Dictionary(uniqueKeysWithValues: try places().map { ($0.id, $0) })
        return values.filter { $0.valid(map, now: now) }
    }
}
