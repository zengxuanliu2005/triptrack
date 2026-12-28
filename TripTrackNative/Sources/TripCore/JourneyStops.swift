import Foundation

package struct StopChanges: Codable, Hashable {
    package var duration: Int
    package var fixed: Int?
    package var mode: Mode
    package var note: String
    package init(_ item: FieldStop) {
        duration = item.minutes
        fixed = item.fixed
        mode = item.mode
        note = item.memo
    }
    func check() throws {
        try require(
            (1...1440).contains(duration) && (0..<1440).contains(fixed ?? 0) && note.count <= 12000, "请检查到达时间、停留时长或备注")
    }
}

package struct DayTiming {
    package let arrival, departure, travel: Int?
    package let late: Int
}

extension TravelState {
    // A route belongs to the ordered pair, not just to its destination.
    package func timings(_ rows: [FieldStop], start: Int, estimates: [String: Int]) -> [String: DayTiming] {
        var cursor: Int? = start
        var prior: FieldStop?
        var result = [String: DayTiming]()
        for row in rows where visit(row.id)?.state != .skipped {
            var travel: Int?
            if prior == nil, row.ticket?.hasSuffix("/1") == true, let fixed = row.fixed {
                cursor = min(start, fixed)
            }
            if let prior {
                let manual =
                    row.planned?.manualFrom == prior.id && row.planned?.transport == row.mode
                    && original(prior.id)?.point == prior.point && original(row.id)?.point == row.point
                    && original(prior.id)?.title == prior.title && original(row.id)?.title == row.title
                travel = (manual ? row.planned?.manualMinutes : nil) ?? estimates[row.id]
                cursor = cursor.flatMap { time in travel.map { time + $0 } }
            }
            let late = row.fixed.flatMap { fixed in cursor.map { max(0, $0 - fixed) } } ?? 0
            let arrival = row.fixed ?? cursor
            cursor = arrival.map { $0 + late + row.minutes }
            result[row.id] = DayTiming(arrival: arrival, departure: cursor, travel: travel, late: late)
            prior = row
        }
        return result
    }
    package func impact(_ item: FieldStop) -> StopImpact {
        let records = activeEvents.filter { $0.station == item.id && ($0.bill != nil || $0.note != nil) }
        return StopImpact(records: records, memo: item.memo)
    }
}

package struct StopImpact {
    fileprivate let records: [FieldEvent]
    fileprivate let extra: String?
    package let photos, notes, bills: Int
    init(records: [FieldEvent], memo: String = "") {
        self.records = records
        let entries = records.compactMap(\.note)
        let text = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        extra = !text.isEmpty && !entries.contains { $0.text == text } ? text : nil
        photos = Set(entries.flatMap { $0.photos.map(\.id) }).count
        notes = entries.filter { !$0.text.isEmpty || $0.rating > 0 }.count + (extra == nil ? 0 : 1)
        bills = records.count - entries.count
    }
    package var hasRecords: Bool { !records.isEmpty || extra != nil }
    package var label: String {
        [photos > 0 ? "\(photos) 张照片" : nil, notes > 0 ? "\(notes) 条备注" : nil, bills > 0 ? "\(bills) 笔消费" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

extension Store {
    package func editStop(
        _ state: TravelState, _ item: FieldStop, title: String, place: Place? = nil,
        day: String, index: Int, changes: StopChanges
    ) throws {
        let name = try clean(place?.name ?? title)
        try changes.check()
        try require(
            state.plan.days.contains { $0.id == day } && state.stop(item.id) == item && item.withdrawn != true,
            "途经点已更新，请重新打开")
        let others = state.itinerary(day).filter { $0.id != item.id }
        try require((0...others.count).contains(index), "位置超出当天行程")
        let moving = item.day != day || state.itinerary(day).firstIndex(of: item) != index
        let position =
            moving
            ? try Rank.between(
                index > 0 ? others[index - 1].rank : nil, index < others.count ? others[index].rank : nil) : item.rank
        let same = name == item.title && place == nil
        var revised = FieldStop(
            id: item.id, day: day, title: name, address: same ? item.address : place?.address ?? "",
            point: same ? item.point : place?.point, rank: position, planned: item.planned)
        revised.changes = changes
        revised.ticket = same ? item.ticket : nil
        revised.placeRef = same ? item.placeRef : place?.id
        var updates: [(String, FieldValue, String?, String?)] = [
            ("replace/" + item.id, .replacement(revised), day, item.id)
        ]
        if moving {
            updates.append(("order/" + item.id, .position(position), day, item.id))
        }
        try transact(state, updates: updates)
    }

    // Keep both the plan and history intact. Removal only masks this occurrence,
    // never its place, other occurrences, the system photo library or cloud assets.
    package func removeStop(_ state: TravelState, _ item: FieldStop, keepRecords: Bool = true) throws {
        try require(state.itinerary(item.day).contains(item), "途经点已更新，请重新打开")
        let impact = state.impact(item)
        var hidden = item
        hidden.withdrawn = true
        var updates: [(String, FieldValue, String?, String?)] = [
            ("replace/" + item.id, .replacement(hidden), item.day, item.id)
        ]
        if keepRecords {
            if let text = impact.extra {
                let note = JournalNote(text: text)
                updates.append(("note/" + note.id, .note(note), item.day, item.id))
            }
        } else {
            try require(
                !state.conflicts.contains { key in state.heads[key]?.contains { $0.station == item.id } == true },
                "关联记录有冲突，请先在 Mac 处理")
            for e in impact.records { updates.append((e.key, .removed, e.day, e.station)) }
            if state.visit(item.id) != nil { updates.append(("visit/" + item.id, .removed, item.day, item.id)) }
        }
        try transact(state, updates: updates)
    }
}

// Scroll positions are measured from the leading edge of the current stop.
// Positive offsets are free scrolling through the upcoming list.
package enum DayPose: String, Equatable {
    case focus, history, map, overview
    package static func startup(_ saved: String?, legacyMap: Bool?) -> DayPose {
        if let saved, let mode = DayPose(rawValue: saved), mode != .history { return mode }
        return legacyMap == false ? .focus : .map
    }
    package var showsMap: Bool { self == .map || self == .overview }
    package static func target(
        start: Double, offset: Double, velocity: Double, history: Double, map: Double, proposed: Double,
        middle: Double? = nil
    ) -> Double {
        let delta = offset - start
        let pulling = velocity < -0.18 || (velocity <= 0.18 && delta < -20)
        let pushing = velocity > 0.18 || (velocity >= -0.18 && delta > 20)
        if start > 2 && offset > 0 { return max(0, proposed) }
        if start > 2 && offset > -22 { return 0 }
        if start >= -2 && offset >= 0 && !pulling { return max(0, proposed) }
        if let middle, middle > history && middle < map {
            let fromMap = start <= -(map + middle) / 2
            let fromOverview = !fromMap && start <= -(middle + history) / 2
            if pushing {
                if fromMap && velocity < 1.1 && offset < -middle * 0.50 { return -middle }
                return 0
            }
            if pulling {
                if fromOverview || fromMap || velocity <= -1.1 || offset <= -(map + middle) / 2 { return -map }
                if history > 0 && start >= -2 && offset > -(history + middle) / 2 { return -history }
                return -middle
            }
            return [0, -history, -middle, -map].min { abs($0 - start) < abs($1 - start) } ?? 0
        }
        if pushing { return 0 }
        if pulling {
            if velocity <= -1.1 || history < 1 || start <= -history + 2 || offset < -history - (map - history) * 0.55 {
                return -map
            }
            return -history
        }
        return [0, -history, -map].min { abs($0 - start) < abs($1 - start) } ?? 0
    }
}
