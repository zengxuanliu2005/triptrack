import CryptoKit
import Foundation
import GRDB

package struct Batch: Record {
    package let uuid, tripId, sourceRef, status: String
    package let requestId: String?
}
package struct Proposal: Codable, Hashable {
    package var kind: String
    package var name, city, category, address, evidence, url: String?
    package var dayId, itemId, beforeId, placeId: String?
    package var baseVersion, duration, fixedMinute: Int?
    package var mode: Mode?
    package var reference, start, end: String?
    package var origin, destination: Endpoint?
    package var schedule: Bool?
    package var highlights: [String]?

    package init(place: String, city: String, category: String, url: String? = nil, day: String? = nil) {
        self.kind = "place"
        self.name = place
        self.city = city
        self.category = category
        self.url = url
        dayId = day
    }

    package static func decode(_ data: Data) throws -> Proposal {
        let fields: Set<String> = [
            "kind", "name", "city", "category", "address", "evidence", "url", "dayId", "itemId", "beforeId",
            "baseVersion", "duration", "mode", "fixedMinute", "reference", "start", "end", "origin", "destination",
            "schedule", "placeId", "highlights",
        ]
        guard data.count <= 20_000, let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            Set(obj.keys).isSubset(of: fields)
        else { throw TripError("未知或越权字段，不能指定坐标、审核结果或同步版本") }
        let p = try JSONDecoder().decode(Proposal.self, from: data)
        for raw in [p.name, p.city, p.category, p.address, p.reference, p.start, p.end].compactMap({ $0 }) {
            _ = try clean(raw, 500, optional: true)
        }
        if let source = p.url {
            guard let u = URLComponents(string: source), u.scheme == "https", u.host?.isEmpty == false, u.user == nil,
                u.password == nil,
                source.utf8.count <= 1000
            else { throw TripError("来源仅允许不含凭据的 HTTPS 链接") }
        }
        if let content = p.evidence { _ = try clean(content, 1800, optional: true) }
        for id in [p.dayId, p.itemId, p.beforeId, p.placeId].compactMap({ $0 }) {
            try require(UUID(uuidString: id) != nil, "提案中的引用需要 UUID")
        }
        let common: Set<String> = ["kind", "url", "evidence"]
        let keys: Set<String>
        switch p.kind {
        case "place":
            keys = [
                "name", "city", "category", "address", "dayId", "beforeId", "duration", "mode", "fixedMinute",
                "placeId", "highlights",
            ]
            if let highlights = p.highlights { try Place.checkHighlights(highlights) }
            _ = try clean(p.name ?? "")
            _ = try clean(p.city ?? "")
            _ = try clean(p.category ?? "景点", 40)
            try require((1...1440).contains(p.duration ?? 60) && (0...1439).contains(p.fixedMinute ?? 0), "时间无效")
            try require(p.itemId == nil && p.baseVersion == nil && (p.beforeId == nil || p.dayId != nil), "地点引用无效")
        case "move":
            // Older proposals include the display name and city for review.
            // A move always resolves the original place via itemId.
            keys = ["itemId", "dayId", "beforeId", "baseVersion", "name", "city", "category"]
            try require(
                p.dayId != nil && p.itemId != nil && (p.baseVersion ?? 0) > 0 && p.itemId != p.beforeId,
                "改序需要 itemId、dayId、baseVersion")
        case "booking":
            keys = ["name", "category", "start", "end", "reference", "origin", "destination", "schedule"]
            try p.origin?.validate(obj["origin"])
            try p.destination?.validate(obj["destination"])
            if p.category == "hotel" {
                try require(p.destination == nil, "酒店只需入住地点")
            } else {
                try require((p.origin == nil) == (p.destination == nil), "请同时提供出发地和到达地")
            }
            if p.schedule == true { try require(p.origin != nil, "安排订单需提供地点") }
            _ = try clean(p.name ?? "")
            try require(
                ["flight", "hotel", "train", "rental"].contains(p.category ?? ""), "预订类型须为 flight、hotel、train 或 rental")
            func readDate(_ value: String?) -> Date? {
                guard let s = value,
                    s.range(
                        of:
                            #"^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])$"#,
                        options: .regularExpression) != nil
                else { return nil }
                let d = String(s.prefix(10))
                guard (try? Dates.strings(d, d)) != nil else { return nil }
                let iso = ISO8601DateFormatter()
                if s.contains(".") { iso.formatOptions.insert(.withFractionalSeconds) }
                return iso.date(from: s)
            }
            guard let a = readDate(p.start), let b = readDate(p.end), a < b else {
                throw TripError("预订起止时间需为带时区的 ISO 8601 时间")
            }
        default: throw TripError("不支持的提案类型")
        }
        try require(Set(obj.keys).isSubset(of: common.union(keys)), "提案包含与类型不符的字段")
        return p
    }
    func canonical() throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try enc.encode(self), as: UTF8.self)
    }
}
package struct ReviewItem: Identifiable, Codable {
    package let id, batchId, tripId, source: String
    package let proposal: Proposal
    package let decision, resultId, issue: String?
    package let duplicateIDs: [String]
    package var group: String {
        proposal.kind == "move" ? "调整顺序" : (proposal.kind == "booking" ? "预订草稿" : proposal.category ?? "景点")
    }
    /// Only the source citation may differ. Different dates, addresses,
    /// insertion points or durations require independent decisions.
    package var samePlan: Proposal? {
        guard proposal.kind == "place" else { return nil }
        var p = proposal
        p.url = nil
        p.evidence = nil
        return p
    }
}
package struct Decision {
    package let id: String
    package let accept: Bool
    package let merge: String?
    package let location: Point?
    package let locationAddress: String?
    package let distinct: Bool
    package let endpointLocations: [Int: Point]
    package init(
        _ id: String, accept: Bool = true, merge: String? = nil, distinct: Bool = false, location: Point? = nil,
        address: String? = nil, endpointLocations: [Int: Point] = [:]
    ) {
        self.endpointLocations = endpointLocations
        self.location = location
        self.locationAddress = address
        self.id = id
        self.accept = accept
        self.merge = merge
        self.distinct = distinct
    }
}
private let stageStamp = "updated_at=\(nowSQL),sync_version=sync_version+1"
func batchIn(_ db: Database, _ id: String) throws -> Batch {
    guard
        let b = try Batch.fetchOne(db, sql: "SELECT * FROM staging_batches WHERE uuid=? AND \(active)", arguments: [id])
    else {
        throw TripError("没有找到提案批次")
    }
    return b
}
func checkRef(_ p: Proposal, trip: String, db: Database) throws {
    try Store.checkTrip(db, trip)
    if let id = p.placeId {
        let saved = try Place.fetchOne(db, sql: "SELECT * FROM places WHERE uuid=? AND \(active)", arguments: [id])
        try require(
            saved?.name == p.name && saved?.city == p.city
                && ((p.address ?? "").isEmpty || p.address == saved?.address), "引用的收藏与名称、地址或城市不一致")
    }
    if p.kind == "booking" { try Store.checkBooking(db, trip: trip, proposal: p) }
    if let day = p.dayId {
        try require(
            try Int.fetchOne(
                db, sql: "SELECT count(*) FROM trip_days WHERE uuid=? AND trip_id=? AND \(active)",
                arguments: [day, trip]) == 1, "日期不属于当前旅行")
        if let before = p.beforeId {
            try require(
                try Int.fetchOne(
                    db, sql: "SELECT count(*) FROM itinerary_items WHERE uuid=? AND day_id=? AND \(active)",
                    arguments: [before, day]) == 1, "插入位置已变化")
        }
    }
    if p.kind == "move" {
        try require(
            try Int.fetchOne(
                db, sql: "SELECT sync_version FROM itinerary_items WHERE uuid=? AND trip_id=? AND \(active)",
                arguments: [p.itemId, trip]) == p.baseVersion, "原行程已变更，需要重新提案")
    }
}
private func duplicates(_ p: Proposal, _ db: Database) throws -> [String] {
    guard p.kind == "place" else { return [] }
    return try String.fetchAll(
        db,
        sql:
            "SELECT uuid FROM places WHERE name=trim(?) COLLATE NOCASE AND city=trim(?) COLLATE NOCASE AND \(active) ORDER BY uuid",
        arguments: [p.name, p.city])
}

extension Store {
    package func batches(_ trip: String) throws -> [Batch] {
        try staging.read {
            try Batch.fetchAll(
                $0, sql: "SELECT * FROM staging_batches WHERE trip_id=? AND \(active) ORDER BY created_at DESC",
                arguments: [trip])
        }
    }
    package func createBatch(trip: String, source: String) throws -> String {
        try main.read { try Self.checkTrip($0, trip) }
        let id = freshID()
        let src = try clean(source, 250)
        try staging.write { db in
            try db.execute(
                sql:
                    "INSERT INTO staging_batches(uuid,device_id,trip_id,source_ref,status) VALUES(?,'local-cli',?,?,'draft')",
                arguments: [id, trip, src])
        }
        return id
    }
    package func propose(batch: String, proposals: [Proposal]) throws -> [String] {
        try require((1...200).contains(proposals.count), "单次提交 1 至 200 项")
        return try staging.write { q in
            let b = try batchIn(q, batch)
            try require(b.status == "draft", "该批次已经提交")
            return try self.main.read { db in
                try proposals.map { p in
                    let body = try p.canonical()
                    let validated = try Proposal.decode(Data(body.utf8))
                    try checkRef(validated, trip: b.tripId, db: db)
                    let fingerprint = SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
                    if let known = try String.fetchOne(
                        q, sql: "SELECT uuid FROM staging_items WHERE batch_id=? AND fingerprint=?",
                        arguments: [batch, fingerprint])
                    {
                        return known
                    }
                    let id = freshID()
                    try q.execute(
                        sql:
                            "INSERT INTO staging_items(uuid,device_id,batch_id,kind,payload,fingerprint) VALUES(?,'local-cli',?,?,?,?)",
                        arguments: [id, batch, p.kind, body, fingerprint])
                    return id
                }
            }
        }
    }

    private func reviewed(_ q: Database, batch b: Batch) throws -> [ReviewItem] {
        let rows = try Row.fetchAll(
            q, sql: "SELECT * FROM staging_items WHERE batch_id=? AND \(active) ORDER BY rowid", arguments: [b.id])
        return try main.read { db in
            try rows.map { row in
                let p = try Proposal.decode(Data((row["payload"] as String).utf8))
                var warning: String?
                do { try checkRef(p, trip: b.tripId, db: db) } catch { warning = error.localizedDescription }
                return ReviewItem(
                    id: row["uuid"], batchId: b.id, tripId: b.tripId, source: b.sourceRef,
                    proposal: p, decision: row["decision"], resultId: row["result_id"], issue: warning,
                    duplicateIDs: try duplicates(p, db))
            }
        }
    }
    package func items(_ batch: String) throws -> [ReviewItem] {
        try staging.read { q in try self.reviewed(q, batch: batchIn(q, batch)) }
    }
    package func pending(_ trip: String) throws -> [ReviewItem] {
        try batches(trip).filter { $0.status == "submitted" }.flatMap { try items($0.id) }.filter { $0.decision == nil }
    }
    @discardableResult
    package func submit(batch: String, request: String) throws -> Batch {
        let token = try clean(request, 128)
        return try staging.write { q in
            let b = try batchIn(q, batch)
            if b.requestId == token { return b }
            try require(b.status == "draft", "批次已提交，不能修改请求编号")
            let all = try self.reviewed(q, batch: b)
            try require(!all.isEmpty && all.allSatisfy { $0.issue == nil }, "批次为空或包含失效的提案")
            try q.execute(
                sql: "UPDATE staging_batches SET request_id=?, status='submitted', \(stageStamp) WHERE uuid=?",
                arguments: [token, batch])
            return try batchIn(q, batch)
        }
    }

    /// The UI passes back exactly the items displayed. A changed proposal must
    /// be reviewed again. Keep staging locked until the main receipt commits.
    package func decide(
        _ choices: [Decision], preview: [ReviewItem], combineSources: Bool = false, expectedRevision: Int64? = nil
    ) throws {
        try require(!agent, "CLI 无审核权限")
        try require(!choices.isEmpty, "请选择提案")
        try require(Set(preview.map(\.id)).count == preview.count, "重复的预览项目")
        let seen = Dictionary(uniqueKeysWithValues: preview.map { ($0.id, $0) })
        try require(Set(choices.map(\.id)).count == choices.count, "提案不能重复审核")
        try staging.write { q in
            let approved = try self.main.write { db -> [String: String] in
                if let expectedRevision {
                    let now =
                        try Int64.fetchOne(db, sql: "SELECT max(seq) FROM change_log WHERE entity NOT LIKE 'journey/%'")
                        ?? 0
                    try require(now == expectedRevision, "当前行程已更新，请重新预览")
                }
                var results = [String: String]()
                var combined = [Proposal: (trip: String, place: String, result: String, decision: Decision)]()
                for choice in choices {
                    guard let shown = seen[choice.id],
                        let row = try Row.fetchOne(
                            q, sql: "SELECT * FROM staging_items WHERE uuid=? AND \(active)", arguments: [choice.id])
                    else { throw TripError("预览失效") }
                    let b = try batchIn(q, row["batch_id"])
                    let p = try Proposal.decode(Data((row["payload"] as String).utf8))
                    try require(
                        shown.proposal == p && shown.batchId == b.id && shown.source == b.sourceRef
                            && shown.tripId == b.tripId, "提案内容已变化，请重新预览")
                    if let decision: String = row["decision"] {
                        try require((decision == "accepted") == choice.accept, "该提案已经审核")
                        continue
                    }
                    try require(b.status == "submitted", "待提交的提案不能入库")
                    if let receipt = try String.fetchOne(
                        db, sql: "SELECT result_id FROM applied_proposals WHERE uuid=? AND trip_id=?",
                        arguments: [choice.id, b.tripId])
                    {
                        try require(choice.accept, "该提案已入库，请恢复确认状态")
                        results[choice.id] = receipt
                        continue
                    }
                    guard choice.accept else { continue }
                    try checkRef(p, trip: b.tripId, db: db)
                    let result: String
                    switch p.kind {
                    case "place":
                        if combineSources, let key = shown.samePlan, let earlier = combined[key] {
                            try require(
                                earlier.trip == b.tripId && earlier.decision.merge == choice.merge
                                    && earlier.decision.distinct == choice.distinct
                                    && earlier.decision.location == choice.location
                                    && earlier.decision.locationAddress == choice.locationAddress,
                                "同名地点的选址或合并选择不同，请分开审核")
                            _ = try Self.addPlace(
                                db, trip: b.tripId, name: p.name!, city: p.city!, category: p.category ?? "景点",
                                address: p.address ?? "", point: nil, merge: earlier.place, source: p.url ?? b.sourceRef
                            )
                            result = earlier.result
                            break
                        }
                        if let id = p.placeId { try require(choice.merge == id, "请核对所选收藏") }
                        let dup = try duplicates(p, db)
                        if let merge = choice.merge {
                            try require(dup.contains(merge) && shown.duplicateIDs.contains(merge), "合并目标已变化")
                        } else if !dup.isEmpty && !(choice.distinct && Set(dup) == Set(shown.duplicateIDs)) {
                            throw TripError("「\(p.name ?? "")」可能重复，请明确合并或作为新地点保存")
                        }
                        let place = try Self.addPlace(
                            db, trip: b.tripId, name: p.name!, city: p.city!, category: p.category ?? "景点",
                            address: choice.locationAddress ?? p.address ?? "", point: choice.location,
                            merge: choice.merge, source: p.url ?? b.sourceRef)
                        if let highlights = p.highlights {
                            try Store.saveHighlights(db, place: place, highlights: highlights)
                            if choice.merge != nil {
                                try db.execute(sql: "UPDATE places SET \(stamp) WHERE uuid=?", arguments: [place])
                            }
                        }
                        if let d = p.dayId {
                            result = try Self.insert(
                                db, trip: b.tripId, day: d, place: place, before: p.beforeId,
                                duration: p.duration ?? 60, mode: p.mode ?? .walk, fixed: p.fixedMinute)
                        } else {
                            result = place
                        }
                        if combineSources, let key = shown.samePlan {
                            combined[key] = (b.tripId, place, result, choice)
                        }
                    case "move":
                        try Self.move(
                            db, trip: b.tripId, item: p.itemId!, version: p.baseVersion!, day: p.dayId!,
                            before: p.beforeId)
                        result = p.itemId!
                    case "booking":
                        result = try Self.acceptBooking(
                            db, trip: b.tripId, proposal: p, choice: choice, source: b.sourceRef)
                    default: throw TripError("提案不受支持")
                    }
                    try db.execute(
                        sql: "INSERT INTO applied_proposals(uuid,trip_id,result_id) VALUES(?,?,?)",
                        arguments: [choice.id, b.tripId, result])
                    results[choice.id] = result
                }
                return results
            }
            for choice in choices {
                try q.execute(
                    sql:
                        "UPDATE staging_items SET decision=?,result_id=?,\(stageStamp) WHERE uuid=? AND decision IS NULL",
                    arguments: [choice.accept ? "accepted" : "rejected", approved[choice.id], choice.id])
            }
            try q.execute(
                sql: """
                    UPDATE staging_batches SET status='reviewed',\(stageStamp)
                    WHERE status='submitted' AND NOT EXISTS(SELECT 1 FROM staging_items WHERE batch_id=staging_batches.uuid AND decision IS NULL)
                    """)
        }
    }
}
