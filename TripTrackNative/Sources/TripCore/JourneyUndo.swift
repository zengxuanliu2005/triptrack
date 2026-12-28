import Foundation
import GRDB

package enum TripShelf: String, Codable { case active, archived, trash }
package struct HistoryAction: Codable, Identifiable, Equatable {
    package let id: String
    package let title: String
    package let returnDay: String?
    let originals: [String]
    var tips: [String: String]
}
extension Store {
    package func shelf() throws -> [String: TripShelf] {
        try meta("local.trip.shelf", [String: TripShelf].self) ?? [:]
    }
    package func classify(_ id: String, as value: TripShelf) throws {
        try require(!agent && (try localPlans()).contains { $0.id == id }, "本机未找到这趟旅行")
        var list = try shelf()
        list[id] = value
        try saveMeta("local.trip.shelf", list)
    }
    static func historyKey(_ state: TravelState, _ device: String) -> String {
        "local.undo/" + state.plan.id + "/" + state.plan.generation + "/" + device
    }
    package func undoHint(_ state: TravelState) throws -> HistoryAction? {
        let key = Self.historyKey(state, try deviceID)
        let history = try meta(key, [HistoryAction].self) ?? []
        return HistoryAction.latest(history, in: state)
    }

    static func track(_ db: Database, _ state: TravelState, _ batch: [FieldEvent], undo: String?) throws {
        guard let head = batch.first else { return }
        let key = historyKey(state, head.device)
        var history = [HistoryAction]()
        if let data = try Data.fetchOne(db, sql: "SELECT body FROM journey_meta WHERE key=?", arguments: [key]) {
            history = try JSONDecoder().decode([HistoryAction].self, from: data)
        }
        if let undo {
            guard let last = HistoryAction.latest(history, in: state), last.id == undo else {
                throw TripError("撤销目标已变化")
            }
            history.removeAll { $0.id == undo || !$0.readyForLater(state) }
            let indexed = Dictionary(uniqueKeysWithValues: state.events.map { ($0.id, $0) })
            for (original, inverse) in zip(last.originals, batch) {
                guard let prior = indexed[original]?.parents.first,
                    let i = history.lastIndex(where: { $0.tips[inverse.key] == prior })
                else { continue }
                history[i].tips[inverse.key] = inverse.id
            }
        } else {
            let previous = head.station.flatMap { state.stop($0) }
            let title: String
            switch head.value {
            case .addition: title = batch.count > 1 ? "添加两站" : "添加"
            case .position: title = "调序"
            case .replacement(let row):
                title =
                    row.parked == true ? "移回想去" : row.withdrawn == true ? "移除" : previous?.day != row.day ? "移站" : "编辑"
            case .visit(let visit):
                title = visit.state == .skipped ? "跳过" : visit.state == .done ? "完成" : "到达"
            default: return
            }
            // Undo only this deletion's tombstones or its own copy of the stop memo.
            // Independently written notes and bills are outside the group.
            let scoped = batch.filter { event in
                ["visit/", "replace/", "add/", "order/"].contains { event.key.hasPrefix($0) }
                    || event.isLinkedChange(in: head)
            }
            guard !scoped.isEmpty else { return }
            let day = previous?.day ?? head.day
            let stamp =
                state.plan.days.first { $0.id == day }.map {
                    " · " + String($0.date.suffix(5)).replacingOccurrences(of: "-", with: "/")
                } ?? ""
            history.append(
                HistoryAction(
                    id: head.id, title: "撤销" + title + stamp, returnDay: day, originals: scoped.map(\.id),
                    tips: Dictionary(uniqueKeysWithValues: scoped.map { ($0.key, $0.id) })))
            history = Array(history.suffix(30))
        }
        try db.execute(
            sql: "INSERT INTO journey_meta(key,body) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET body=excluded.body",
            arguments: [key, try Codec.data(history)])
    }
    package func undo(_ state: TravelState, action: HistoryAction) throws {
        guard try undoHint(state) == action else { throw TripError("记录已改变，请重新查看撤销内容") }
        let indexed = Dictionary(uniqueKeysWithValues: state.events.map { ($0.id, $0) })
        let device = try deviceID
        let updates = try action.originals.map { id -> (String, FieldValue, String?, String?) in
            guard let event = indexed[id], event.device == device, event.parents.count <= 1 else {
                throw TripError("未找到这台设备的操作")
            }
            let prior = event.parents.first.flatMap { indexed[$0] }
            guard event.parents.isEmpty || prior?.key == event.key else { throw TripError("缺少原记录，无法完整撤销") }
            return (event.key, prior?.value ?? .removed, prior?.day ?? event.day, prior?.station ?? event.station)
        }
        try transact(state, updates: updates, undo: action.id)
    }
}
extension FieldEvent {
    fileprivate func isLinkedChange(in head: FieldEvent) -> Bool {
        guard case .replacement(let row) = head.value, row.withdrawn == true,
            let group, group == head.group, device == head.device, station == row.id
        else { return false }
        switch value {
        case .removed: return key.hasPrefix("note/") || key.hasPrefix("bill/")
        case .note(let memo):
            return parents.isEmpty && memo.photos.isEmpty && memo.rating == 0
                && memo.text == row.memo.trimmingCharacters(in: .whitespacesAndNewlines)
        default: return false
        }
    }
}
extension HistoryAction {
    // Earlier clients saved only the stop and visit IDs. Complete that action from
    // the immutable event group before checking for later edits or conflicts.
    fileprivate static func latest(_ history: [Self], in state: TravelState) -> Self? {
        for action in history.reversed() where action.ready(state) {
            guard let head = state.events.last(where: { $0.id == action.id }) else { continue }
            guard let count = head.groupSize, count > action.originals.count,
                case .replacement(let row) = head.value, row.withdrawn == true
            else { return action }
            let group = state.events.filter { $0.group == head.group }
            guard group.count == count else { continue }
            var tips = action.tips
            var ids = action.originals
            for event in group where event.isLinkedChange(in: head) && tips[event.key] == nil {
                tips[event.key] = event.id
                ids.append(event.id)
            }
            let restored = Self(
                id: action.id, title: action.title, returnDay: action.returnDay, originals: ids, tips: tips)
            if restored.ready(state) { return restored }
        }
        return nil
    }

    fileprivate func readyForLater(_ state: TravelState) -> Bool {
        return returnDay == nil || state.plan.days.contains { $0.id == returnDay }
    }
    fileprivate func ready(_ state: TravelState) -> Bool {
        guard readyForLater(state) else { return false }
        let conflicts = Set(state.conflicts)
        return tips.allSatisfy { key, value in !conflicts.contains(key) && state.heads[key]?.first?.id == value }
    }
}

package enum SwipeResult: Equatable {
    case cancel, previousDay, nextDay, revealSkip, revealDelete
    package static func evaluate(card: Bool, width: Double, x: Double, y: Double)
        -> SwipeResult
    {
        let d = abs(x)
        guard width > 0, d >= 50, d > abs(y) * 2 else { return .cancel }
        if !card {
            guard d >= max(84, width * 0.27) else { return .cancel }
            return x > 0 ? .previousDay : .nextDay
        }
        guard d >= width * 0.20 else { return .cancel }
        return x > 0 ? .revealSkip : .revealDelete
    }
}

extension HistoryAction {
    package func preview(in state: TravelState) throws -> String {
        guard ready(state) else { throw TripError("行程已变化，请重新查看") }
        var prior = state
        let index = Dictionary(uniqueKeysWithValues: state.events.map { ($0.id, $0) })
        var ids = [String]()
        var records = [FieldEvent]()
        var copiedMemo = false
        for id in originals {
            guard let change = index[id], let station = change.station else { throw TripError("找不到原操作") }
            if !ids.contains(station) { ids.append(station) }
            prior.heads[change.key] = change.parents.compactMap { index[$0] }
            if let head = index[self.id], change.isLinkedChange(in: head) {
                if case .note = change.value {
                    copiedMemo = true
                    continue
                }
                guard let record = prior.heads[change.key]?.first, record.note != nil || record.bill != nil else {
                    throw TripError("缺少原记录，无法完整撤销")
                }
                records.append(record)
            }
        }
        func date(_ day: String) -> String {
            guard let date = state.plan.days.first(where: { $0.id == day })?.date else { return "原日期" }
            return String(date.suffix(5)).replacingOccurrences(of: "-", with: "/")
        }
        let summary = try ids.map { id in
            guard let now = state.stop(id) else { throw TripError("途经点已变化") }
            guard let old = prior.stop(id) else { return "从 \(date(now.day)) 移除新增的「\(now.title)」" }
            if old.parked == true { return "将「\(old.title)」移回想去" }
            if let v = state.visit(id), prior.visit(id) != v {
                let status = prior.visit(id)?.state == .arrived ? "已到达" : "未完成"
                return "\(date(now.day)) 的「\(now.title)」将恢复为\(status)"
            }
            let n = prior.itinerary(old.day).firstIndex(where: { $0.id == id }).map { $0 + 1 }
            let target = date(old.day) + (n.map { " 第 \($0) 站" } ?? "")
            if old.day != now.day { return "「\(old.title)」将从 \(date(now.day)) 移回 \(target)" }
            if old.title != now.title { return "\(target) 将从「\(now.title)」恢复为「\(old.title)」" }
            if now.withdrawn == true || now.parked == true || old.rank != now.rank {
                return "「\(old.title)」将恢复到 \(target)"
            }
            var details = [String]()
            if old.minutes != now.minutes { details.append("停留 \(old.minutes) 分钟") }
            if old.fixed != now.fixed { details.append(old.fixed.map { Dates.clock($0) + " 到达" } ?? "自动安排到达时间") }
            if old.mode != now.mode { details.append(old.mode.title) }
            if old.memo != now.memo { details.append("原备注") }
            return "「\(old.title)」将恢复" + (details.isEmpty ? "原安排" : details.joined(separator: "、"))
        }.joined(separator: "\n")
        if copiedMemo { return summary + "\n保留的备注将移回途经点。" }
        guard !records.isEmpty else { return summary }
        let impact = StopImpact(records: records)
        let media = impact.photos > 0 ? "\n仅恢复照片关联，不补回缺失的原图。" : ""
        return summary + "\n同时恢复 " + impact.label + media
    }
}
