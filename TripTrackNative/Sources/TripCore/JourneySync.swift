import Foundation
import GRDB

package struct JourneyBackup: Codable {
    package let plan: PublishedPlan
    package let changes: [FieldEvent]
    package init(_ state: TravelState) {
        plan = state.plan
        changes = state.events
    }
}
package struct SyncReport: Codable {
    package let uploaded: Int
    package let accepted: Int
    package let time: Date
}
extension Store {
    package func setSyncFailed(_ failed: Bool, for plan: PublishedPlan) throws {
        try saveMeta("local.sync.failure/" + plan.id + "/" + plan.generation, failed)
    }

    package func syncFailed(for plan: PublishedPlan) throws -> Bool {
        try meta("local.sync.failure/" + plan.id + "/" + plan.generation, Bool.self) ?? false
    }

    static func validateStream(_ edits: [FieldEvent], plan: PublishedPlan) throws {
        var ids = [String: String]()
        var versions = [String: Set<Int>]()
        var edges = [String: [String]]()
        var waiting = [String: Int]()
        for edit in edits {
            try edit.check()
            try require(edit.trip == plan.id && edit.generation == plan.generation && ids[edit.id] == nil, "旅行或日志编号不符")
            try require(versions[edit.device, default: []].insert(edit.seq).inserted, "设备序列重复")
            ids[edit.id] = edit.key
        }
        for set in Dictionary(grouping: edits.filter { $0.group != nil }, by: { $0.group! }).values {
            try require(
                set.allSatisfy { $0.groupSize == set.count && $0.device == set.first?.device }, "同一操作的记录不完整，请重试同步")
        }
        for seqs in versions.values { try require(seqs.max() == seqs.count, "云端日志缺段，请稍后重试") }
        for edit in edits {
            waiting[edit.id] = edit.parents.count
            for p in edit.parents {
                try require(ids[p] == edit.key, "缺少依赖操作，请重试")
                edges[p, default: []].append(edit.id)
            }
        }
        var queue = waiting.compactMap { $1 == 0 ? $0 : nil }
        var count = 0
        while let id = queue.popLast() {
            count += 1
            for k in edges[id] ?? [] {
                waiting[k, default: 0] -= 1
                if waiting[k] == 0 { queue.append(k) }
            }
        }
        try require(count == edits.count, "发现循环依赖，未写入本机")
    }
    @discardableResult package func merge(_ incoming: [FieldEvent], plan: PublishedPlan, install: Bool = false) throws
        -> Int
    {
        try plan.validate()
        let current = try state(plan)
        var known = Dictionary(uniqueKeysWithValues: current.events.map { ($0.id, $0) })
        var new = [FieldEvent]()
        for edit in incoming {
            if let old = known[edit.id] {
                try require(try Codec.data(old) == Codec.data(edit), "操作编号相同但内容不同")
            } else {
                new.append(edit)
                known[edit.id] = edit
            }
        }
        try Self.validateStream(current.events + new, plan: plan)
        try main.write { db in
            let n = try Int.fetchOne(
                db, sql: "SELECT count(*) FROM change_log WHERE entity=?",
                arguments: ["journey/" + plan.id + "/" + plan.generation])
            try require(n == current.events.count, "同步时新增了本机记录，请重试")
            if install {
                try Self.remember(db, plan.places)
                let key = "plan/" + plan.id
                if let bytes = try Data.fetchOne(db, sql: "SELECT body FROM journey_meta WHERE key=?", arguments: [key])
                {
                    let old = try JSONDecoder().decode(PublishedPlan.self, from: bytes)
                    try Self.remember(db, old.places)
                    try require(
                        plan.writer == old.writer && plan.generation == old.generation && plan.revision >= old.revision,
                        "拒绝覆盖较新行程")
                }
                try db.execute(
                    sql:
                        "INSERT INTO journey_meta(key,body) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET body=excluded.body",
                    arguments: [key, try Codec.data(plan)])
            }
            for e in new { try Self.append(db, e) }
        }
        return new.count
    }
    package func resolve(_ state: TravelState, key: String, keeping chosen: String?) throws {
        try require(state.plan.writer == deviceID && state.conflicts.contains(key), "请在主规划 Mac 处理冲突")
        let chosenEvent = state.heads[key]?.first { $0.id == chosen }
        try require(chosen == nil || chosenEvent != nil, "冲突已经变化")
        try save(
            state, key: key, value: chosenEvent?.value ?? .removed, day: chosenEvent?.day,
            station: chosenEvent?.station, resolve: true)
    }
}

private struct Head: Codable {
    var generation: String
    var seen: [String: Int]
    // Optional for compatibility with build 13. A legacy Head only confirms log sequences.
    var archivedPhotos: [String]?
}
private struct Chunk {
    let device: String
    let lo, hi: Int
    let digest, key: String
    init(_ name: String, prefix: String) throws {
        let parts = name.dropFirst(prefix.count).dropLast(6).split(separator: "_").map(String.init)
        guard parts.count == 4, UUID(uuidString: parts[0]) != nil, let l = Int(parts[1]), let h = Int(parts[2]), l >= 1,
            h >= l, h <= 100_000_000, h - l < 128, parts[3].count == 64
        else { throw TripError("无效日志文件名") }
        device = parts[0]
        lo = l
        hi = h
        digest = parts[3]
        key = name
    }
}

package enum JourneySync {
    static func checkedPut(_ name: String, _ data: Data, _ cloud: any ArchiveTransport) async throws {
        try await cloud.put(name, data: data)
        try require(try await cloud.fetch(name) == data, "文件上传后校验失败")
    }
    private static func snapshotKey(_ plan: PublishedPlan, _ data: Data) -> String {
        "tt1_plan_\(plan.id)_\(plan.revision)_\(Codec.hash(data)).json"
    }
    static func latest(_ names: [String]) throws -> [String: (Int64, String)] {
        var result = [String: (Int64, String)]()
        for name in names where name.hasPrefix("tt1_plan_") && name.hasSuffix(".json") {
            let parts = name.dropLast(5).split(separator: "_").map(String.init)
            guard parts.count == 5, UUID(uuidString: parts[2]) != nil, let revision = Int64(parts[3]), revision > 0,
                parts[4].count == 64
            else { continue }
            if let old = result[parts[2]] {
                if old.0 == revision && old.1 != name { throw TripError("同一行程版本有两份快照，请在 Mac 核对") }
                if old.0 >= revision { continue }
            }
            result[parts[2]] = (revision, name)
        }
        return result
    }
    static func download(_ key: String, _ cloud: any ArchiveTransport) async throws -> PublishedPlan {
        let data = try await cloud.fetch(key)
        let p = try TravelFile.read(data, PublishedPlan.self)
        try require(snapshotKey(p, data) == key, "快照名称或校验值不符")
        try p.validate()
        return p
    }
    package static func discover(_ cloud: any ArchiveTransport) async throws -> [PublishedPlan] {
        let files = try latest(await cloud.list())
        var plans = [PublishedPlan]()
        for (_, name) in files.values { plans.append(try await download(name, cloud)) }
        return plans.sorted(by: PublishedPlan.newestFirst)
    }
    /// Each writer owns its operation stream. Readers verify every contiguous
    /// segment before committing any of the received operations or plan.
    package static func run(store: Store, plan original: PublishedPlan, desktop: Bool, cloud: any ArchiveTransport)
        async throws -> TravelState
    {
        let me = try store.deviceID
        var plan = desktop ? try store.plan(original.id) : original
        try plan.validate()
        let files = try await cloud.list()
        let head = try latest(files)[plan.id]
        if desktop {
            try require(plan.writer == me, "只能从规划设备发布")
            let data = try TravelFile.wrap(plan)
            let name = snapshotKey(plan, data)
            if let head {
                try require(head.0 <= plan.revision, "云端计划版本更新，请先核对设备")
                if head.1 != name {
                    let prev = try await download(head.1, cloud)
                    try require(
                        prev.writer == me && prev.generation == plan.generation && head.0 < plan.revision, "计划由其他设备发布")
                }
            }
            if head?.1 != name { try await checkedPut(name, data, cloud) }
        } else {
            guard let head else { throw TripError("请先在 Mac 发布此旅行") }
            if head.0 >= plan.revision {
                let next = try await download(head.1, cloud)
                try require(plan.writer == next.writer && plan.generation == next.generation, "同步来源发生变化")
                plan = next
            } else {
                throw TripError("云端快照落后，请核实资料库")
            }
        }
        let local = try store.state(plan)
        let listed = Set(files)
        let stream = "tt1_ops_" + plan.generation + "_"
        let ack = "tt1_ack_" + plan.generation + "_"
        var received = [FieldEvent]()
        var remote = [String: Int]()
        let chunks = try files.filter { $0.hasPrefix(stream) && $0.hasSuffix(".jsonl") }.map {
            try Chunk($0, prefix: stream)
        }.sorted { ($0.device, $0.lo) < ($1.device, $1.lo) }
        let own = local.events.filter { $0.device == me }.sorted { $0.seq < $1.seq }
        for c in chunks {
            try require(c.lo == (remote[c.device] ?? 0) + 1, "变更分段不连续，请稍后重试")
            remote[c.device] = c.hi
            if c.device == me {
                try require(c.hi <= own.count, "云端已有这个设备的新记录，保留本机，停止写入")
                let bytes = try segment(Array(own[(c.lo - 1)..<c.hi]))
                try require(Codec.hash(bytes) == c.digest, "设备日志出现分叉，已暂停")
                continue
            }
            if c.hi <= (local.clock[c.device] ?? 0) { continue }
            let bytes = try await cloud.fetch(c.key)
            try require(Codec.hash(bytes) == c.digest, "云端日志校验失败")
            let entries = try bytes.split(separator: 10).map {
                try JSONDecoder().decode(FieldEvent.self, from: Data($0))
            }
            try require(
                entries.count == c.hi - c.lo + 1
                    && entries.enumerated().allSatisfy { $1.device == c.device && $1.seq == c.lo + $0 }, "分段与内容不符")
            received += entries
        }
        var macSeen = 0
        var macArchive = Set<String>()
        for key in files where key.hasPrefix(ack) && key.hasSuffix(".json") {
            let h = try TravelFile.read(await cloud.fetch(key), Head.self)
            try require(
                h.generation == plan.generation && h.seen.allSatisfy { $1 >= 0 && $1 <= (remote[$0] ?? 0) },
                "缺少已确认的云端日志")
            if key == ack + plan.writer + ".json" {
                macSeen = h.seen[me] ?? 0
                macArchive = Set(h.archivedPhotos ?? []).intersection(listed)
            }
        }
        for (device, seq) in local.clock where device != me {
            try require((remote[device] ?? 0) >= seq, "云端变更不完整，请检查资料库")
        }
        try store.merge(received, plan: plan, install: !desktop)
        try await store.flush(local, to: cloud, listed: listed)
        var high = remote[me] ?? 0
        while high < own.count {
            let end = min(high + 128, own.count)
            let data = try segment(Array(own[high..<end]))
            let key = stream + me + "_\(high+1)_\(end)_" + Codec.hash(data) + ".jsonl"
            try await checkedPut(key, data, cloud)
            high = end
        }
        let updated = try store.state(plan)
        var confirmed = updated.clock
        confirmed[me] = high
        let archived = desktop ? try await store.archiveOriginals(updated, from: cloud) : []
        if !desktop, macSeen >= high, high == updated.clock[me, default: 0], updated.conflicts.isEmpty {
            // A previous receipt and a current filename do not prove that the
            // object still matches. Verify before recording a successful sync.
            for asset in store.retained(updated) where macArchive.contains(asset.key) {
                try Task.checkCancellation()
                _ = try await asset.fetch(cloud)
            }
        }
        let record = Head(
            generation: plan.generation, seen: confirmed,
            archivedPhotos: desktop && updated.conflicts.isEmpty ? archived.sorted() : nil)
        let ackKey = ack + me + ".json"
        try await checkedPut(ackKey, TravelFile.wrap(record), cloud)
        try store.saveMeta(
            "report/" + plan.id, SyncReport(uploaded: high, accepted: desktop ? high : macSeen, time: Date()))
        // Keep an independently readable local copy when retiring an upload.
        if desktop || macSeen >= high, high == updated.clock[me, default: 0],
            try store.state(plan).clock == updated.clock
        {
            try store.releaseStaged(updated, archived: desktop ? archived : macArchive)
        }
        return updated
    }
    static func segment(_ edits: [FieldEvent]) throws -> Data {
        var bytes = Data()
        for e in edits {
            bytes.append(try Codec.data(e))
            bytes.append(10)
        }
        return bytes
    }
}
