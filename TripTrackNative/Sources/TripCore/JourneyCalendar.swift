import Foundation

package struct JournalDay {
    package let key: String
    package let travelDay: Day?
    package let events: [FieldEvent]
    package var hasNotes: Bool { events.contains { $0.note != nil || $0.visit != nil } }
    package var hasCosts: Bool { events.contains { $0.bill != nil } }
    package var totals: [String: Int] {
        var result = [String: Int]()
        for e in events {
            if let bill = e.bill, bill.kind != .paid { result[bill.currency, default: 0] += bill.signed }
        }
        return result
    }
}

extension FieldEvent {
    package var visit: Visit? {
        if case .visit(let visit) = value { return visit }
        return nil
    }
    package var recordedAt: Date { bill?.time ?? visit?.departure ?? visit?.arrival ?? time }
}

package struct JourneyCalendar {
    package let days: [String: JournalDay]
    package let months: [String]
    package init(_ state: TravelState) {
        let daysByID = Dictionary(uniqueKeysWithValues: state.plan.days.map { ($0.id, $0) })
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: state.plan.trip.timezone)
        f.dateFormat = "yyyy-MM-dd"
        var dates = Dictionary(uniqueKeysWithValues: state.plan.days.map { ($0.date, [FieldEvent]()) })
        // Trip-wide notes keep their scope. Index by the original entry date,
        // even when an edit is made months after returning home.
        var created = [String: Date]()
        for e in state.events where e.trip == state.plan.id && e.day == nil && e.note != nil {
            created[e.key] = min(created[e.key] ?? e.time, e.time)
        }
        for e in state.activeEvents where e.trip == state.plan.id && e.generation == state.plan.generation {
            guard e.visit != nil || e.bill != nil || e.note != nil else { continue }
            let key = e.day.flatMap { daysByID[$0]?.date } ?? f.string(from: created[e.key] ?? e.recordedAt)
            dates[key, default: []].append(e)
        }
        let travels = Dictionary(uniqueKeysWithValues: state.plan.days.map { ($0.date, $0) })
        var result = [String: JournalDay]()
        for (key, events) in dates {
            result[key] = JournalDay(
                key: key, travelDay: travels[key],
                events: events.sorted {
                    (created[$0.key] ?? $0.recordedAt, $0.id) < (created[$1.key] ?? $1.recordedAt, $1.id)
                })
        }
        days = result
        months = Set(result.keys.map { String($0.prefix(7)) }).sorted()
    }
    /// A Monday-first grid of local calendar dates. No device time zone shift.
    package static func cells(_ month: String) -> [String] {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m) else { return [] }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = c.date(from: DateComponents(year: year, month: m, day: 1)),
            let range = c.range(of: .day, in: .month, for: date)
        else { return [] }
        let pad = (c.component(.weekday, from: date) + 5) % 7
        return Array(repeating: "", count: pad) + range.map { month + String(format: "-%02d", $0) }
    }
}
