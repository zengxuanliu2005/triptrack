import Foundation
import GRDB

package struct TripError: LocalizedError {
    package let errorDescription: String?
    package init(_ message: String) { errorDescription = message }
}

package func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw TripError(message) }
}

package func clean(_ raw: String, _ limit: Int = 160, optional: Bool = false) throws -> String {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    try require((optional || !s.isEmpty) && s.count <= limit && !s.utf8.contains(0), "文字不能为空或超过 \(limit) 字")
    return s
}

package enum Dates {
    private static var formatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }
    package static func strings(_ start: String, _ end: String) throws -> [String] {
        if start.isEmpty && end.isEmpty { return [] }
        let f = formatter
        guard let a = f.date(from: start), let b = f.date(from: end),
            f.string(from: a) == start, f.string(from: b) == end, a <= b
        else {
            throw TripError("请检查日期，结束日期不能早于出发日")
        }
        let count = Int(b.timeIntervalSince(a) / 86400) + 1
        try require(count <= 366, "单次旅行最多 366 天")
        return (0..<count).map { f.string(from: a.addingTimeInterval(Double($0) * 86400)) }
    }
    package static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60) + (minutes >= 1440 ? " +\(minutes/1440)" : "")
    }
}

package struct Destination: Hashable {
    package var name: String
    package var days: Int
    package var timezone: String
    package init(_ name: String, days: Int, timezone: String = "Asia/Shanghai") {
        self.name = name
        self.days = days
        self.timezone = timezone
    }
}
package protocol Record: Codable, FetchableRecord, Identifiable where ID == String {
    var uuid: String { get }
}
extension Record {
    package var id: String { uuid }
    package static var databaseColumnDecodingStrategy: DatabaseColumnDecodingStrategy { .convertFromSnakeCase }
}
package struct Trip: Record, Hashable {
    package let uuid, name, timezone, baseCurrency, status: String
    package let startDate, endDate: String?
    package let syncVersion: Int
}
package struct Day: Record, Hashable {
    package let uuid, tripId, date, title, timezone, city: String
    package let startMinute, syncVersion: Int
}
package struct Member: Record {
    package let uuid, name: String
    package let isOwner: Bool
}
package struct Place: Record, Hashable {
    package let uuid, name, city, category, address: String
    package let latitude, longitude: Double?
    package let coordinateSystem, coordinateSource: String?
    package let verified: Bool
    package var highlights: [String]? = nil
    package var point: Point? {
        guard verified, let lat = latitude, let lon = longitude, let system = coordinateSystem,
            let source = coordinateSource
        else { return nil }
        let p = Point(lat, lon, system, source)
        return p.valid ? p : nil
    }
}
package struct Stop: Record, Hashable {
    package let uuid, dayId, tripId, placeId, position, note: String
    package let fixedMinute, manualMinutes: Int?
    package let manualFrom: String?
    package let plannedDuration, syncVersion: Int
    package let transport: Mode
    package var bookingId: String? = nil
    package var originType: String? = nil
}
package struct Leg: Hashable {
    package let minutes: Int
    package let meters: Int?
    package init(minutes: Int, meters: Int? = nil) {
        self.minutes = minutes
        self.meters = meters
    }
}
package struct Slot: Identifiable {
    package let stop: Stop
    package let arrive, depart: Int
    package let late: Int
    package let approximate: Bool
    package let inbound: Leg?
    package var id: String { stop.id }
}
package func schedule(_ items: [Stop], start: Int, routes: [String: Leg]) -> [Slot] {
    var cursor = start
    var previous: String?
    var unknown = false
    return items.map { item in
        // A passenger arriving from an earlier leg is already in transit before
        // the day's normal sightseeing start. Ordinary appointments still constrain it.
        if previous == nil, item.originType == "booking1", item.bookingId != nil, let fixed = item.fixedMinute {
            cursor = min(start, fixed)
        }
        let manual = previous != nil && previous == item.manualFrom ? item.manualMinutes : nil
        let leg = previous == nil ? nil : (manual.map { Leg(minutes: $0) } ?? routes[item.id])
        if previous != nil && leg == nil { unknown = true }
        cursor += leg?.minutes ?? 0
        let late = item.fixedMinute.map { max(0, cursor - $0) } ?? 0
        let arrival = item.fixedMinute ?? cursor
        let end = max(cursor, arrival) + item.plannedDuration
        let slot = Slot(stop: item, arrive: arrival, depart: end, late: late, approximate: unknown, inbound: leg)
        cursor = end
        if item.fixedMinute != nil && late == 0 { unknown = false }
        previous = item.id
        return slot
    }
}

/// Base-62 fractions with an implicit zero suffix, binary collation, no trailing zero.
package enum Rank {
    static let digits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8)
    package static func between(_ lower: String?, _ upper: String?) throws -> String {
        let a = Array((lower ?? "").utf8)
        let b = Array((upper ?? "").utf8)
        guard lower == nil || !a.isEmpty, upper == nil || !b.isEmpty,
            upper == nil || a.lexicographicallyPrecedes(b), a.last != 48, b.last != 48,
            (a + b).allSatisfy({ digits.contains($0) })
        else { throw TripError("排序键冲突，需要整理当天顺序") }
        var result = [UInt8]()
        var bounded = upper != nil
        for i in 0..<128 {
            let l = i < a.count ? digits.firstIndex(of: a[i])! : 0
            let r = bounded && i < b.count ? digits.firstIndex(of: b[i])! : digits.count
            if r - l >= 2 {
                result.append(digits[(l + r) / 2])
                return String(decoding: result, as: UTF8.self)
            }
            result.append(digits[l])
            if r > l { bounded = false }
        }
        throw TripError("排序位置已满，需要整理当天顺序")
    }
    static func balanced(_ idx: Int) -> String {
        String(format: "%08dV", idx + 1)
    }
}
