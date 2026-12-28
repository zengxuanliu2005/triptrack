import GRDB
import XCTest

@testable import TripCore

final class CoreTests: XCTestCase {
    var dir: URL!
    var store: Store!
    var trip: String!
    var days: [Day]!
    var places: [String]!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try Store(home: dir)
        trip = try store.saveTrip(
            name: "两城", start: "2028-02-28", end: "2028-03-01",
            cities: [Destination("上海", days: 1), Destination("南京", days: 2)], members: ["我", "阿宁"])
        days = try store.days(trip)
        places = try ["书房", "博物馆", "湖"].map { try store.savePlace(trip: trip, name: $0, city: "南京", category: "景点") }
    }
    override func tearDownWithError() throws {
        store = nil
        if let dir, FileManager.default.fileExists(atPath: dir.path) { try FileManager.default.removeItem(at: dir) }
    }
    func count(_ table: String) throws -> Int {
        try store.main.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM \(table)")! }
    }
    func testSchemaAndCalendar() throws {
        XCTAssertEqual(days.map(\.date), ["2028-02-28", "2028-02-29", "2028-03-01"])
        XCTAssertEqual(days.map(\.city), ["上海", "南京", "南京"])
        XCTAssertEqual(try store.members(trip).count, 2)
        XCTAssertEqual(try store.destinations(trip).map(\.days), [1, 2])
        XCTAssertEqual(try store.trips()[0].baseCurrency, "CNY")
        XCTAssertEqual(try store.places(trip).count, 3)
        XCTAssertThrowsError(try Dates.strings("2027-02-29", "2027-03-02"))
        try store.main.read { db in
            XCTAssertEqual(try String.fetchOne(db, sql: "PRAGMA journal_mode"), "wal")
            XCTAssertEqual(try Int.fetchOne(db, sql: "PRAGMA foreign_keys"), 1)
            XCTAssertTrue(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }
    func testFractionalKeys() throws {
        var keys = [String]()
        for n in 0..<600 {
            let idx = (n * 43 + 7) % (n + 1)
            let k = try Rank.between(idx > 0 ? keys[idx - 1] : nil, idx < n ? keys[idx] : nil)
            keys.insert(k, at: idx)
        }
        XCTAssertEqual(keys.sorted(), keys)
        XCTAssertEqual(Set(keys).count, 600)
        XCTAssertThrowsError(try Rank.between("V", "V"))
    }
    func testOrderAndMoves() throws {
        let day = days[1].id
        let a = try store.insert(trip: trip, day: day, place: places[0])
        let c = try store.insert(trip: trip, day: day, place: places[2])
        let b = try store.insert(trip: trip, day: day, place: places[1], before: c)
        let list = try store.stops(day: day)
        XCTAssertEqual(list.map(\.id), [a, b, c])
        let n = try count("change_log")
        try store.move(list[2], day: day, before: a)
        XCTAssertEqual(try count("change_log"), n + 1)
        XCTAssertEqual(try store.stops(day: day).map(\.id), [c, a, b])
        XCTAssertThrowsError(try store.move(list[2], day: day, before: b))
        try store.move(list[1], day: days[0].id, before: nil)
        XCTAssertEqual(try store.stops(day: days[0].id).map(\.id), [b])
        XCTAssertThrowsError(try store.unfavorite(places[1], trip: trip))
        let t2 = try store.saveTrip(
            name: "待定", start: "", end: "", cities: [Destination("北京", days: 1)], members: ["我"])
        XCTAssertThrowsError(try store.insert(trip: t2, day: day, place: places[0]))
    }
    func testEditPreservesOriginalAndDetectsConflict() throws {
        let d = days[0]
        try store.insert(trip: trip, day: d.id, place: places[0])
        let id = try store.insert(trip: trip, day: d.id, place: places[1], fixed: 600)
        try store.freeze(trip)
        let list = try store.stops(day: d.id)
        try store.edit(list[0], duration: 90, fixed: nil, mode: .walk, manual: nil, previous: nil, note: "预留")
        let slots = schedule(try store.stops(day: d.id), start: 540, routes: [id: Leg(minutes: 15)])
        XCTAssertEqual(slots[1].late, 45)
        XCTAssertEqual(slots[1].arrive, 600)
        XCTAssertEqual(try count("itinerary_revisions"), 1)
        try store.remove(list[1])
        XCTAssertEqual(try store.stops(day: d.id).count, 1)
        XCTAssertEqual(try count("itinerary_items"), 2)
    }
    func testAgentReadOnlyAfterClosingWriter() throws {
        store = nil
        let cli = try Store(home: dir, agent: true)
        XCTAssertEqual(try cli.trips().first?.id, trip)
        XCTAssertThrowsError(try cli.archive(trip, archived: true))
        let app = try Store(home: dir)
        try app.archive(trip, archived: true)
        XCTAssertEqual(try cli.trips().first?.status, "archived")
    }
}
