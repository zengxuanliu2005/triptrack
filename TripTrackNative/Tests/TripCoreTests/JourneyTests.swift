import GRDB
import XCTest

@testable import TripCore

final class JourneyTests: XCTestCase {
    var root: URL!
    var mac: Store!
    var phone: Store!
    var plan: PublishedPlan!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        mac = try Store(home: root.appendingPathComponent("Mac"))
        phone = try Store(home: root.appendingPathComponent("Phone"))
        let trip = try mac.makeSample()
        let first = try mac.days(trip)[0]
        for name in ["寺", "桥", "茶室"] {
            let spot = try mac.savePlace(trip: trip, name: name, city: "京都", category: "景点")
            try mac.insert(trip: trip, day: first.id, place: spot)
        }
        plan = try mac.plan(trip)
        try phone.install(TravelFile.read(TravelFile.wrap(plan), PublishedPlan.self))
    }
    override func tearDownWithError() throws {
        phone = nil
        mac = nil
        if let root { try FileManager.default.removeItem(at: root) }
    }
    func testOfflineTravelDoesNotRewriteThePlan() throws {
        let day = plan.days[0].id
        var s = try phone.state(plan)
        let row = s.itinerary(day)
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        try phone.mark(s, row[0], .arrived, at: at)
        XCTAssertThrowsError(try phone.mark(s, row[1], .skipped))
        s = try phone.state(plan)
        try phone.mark(s, row[0], .done, at: at.addingTimeInterval(345))
        s = try phone.state(plan)
        XCTAssertEqual(s.visit(row[0].id)?.arrival, at)
        XCTAssertThrowsError(try phone.replace(s, row[0], with: plan.places[2]))
        try phone.mark(s, row[1], .skipped, reason: "闭馆")
        try phone.mark(phone.state(plan), row[1], nil)
        try phone.replace(phone.state(plan), row[1], with: plan.places[0])
        try phone.shift(phone.state(plan), row[2], by: -1)
        try phone.add(phone.state(plan), day: day, title: "午饭", after: row[0].id)
        phone = nil
        let reopened = try Store(home: root.appendingPathComponent("Phone"))
        let copy = try XCTUnwrap(reopened.localPlans().first)
        let restored = try reopened.state(copy)
        XCTAssertEqual(restored.itinerary(day).map(\.title), ["寺", "午饭", "茶室", plan.places[0].name])
        XCTAssertEqual(restored.events.count, 7)
        XCTAssertNil(restored.visit(row[1].id))
        XCTAssertEqual(restored.visit(row[0].id)?.departure, at.addingTimeInterval(345))
        XCTAssertEqual(try mac.stops(day: day), plan.stops)
        XCTAssertEqual(try mac.state(plan).events.count, 0)
        XCTAssertEqual(plan.localDay(ISO8601DateFormatter().date(from: "2027-04-05T16:05:00Z")!)?.date, "2027-04-06")
    }
    func testBrokenSnapshotPreservesLastPlan() throws {
        var data = try TravelFile.wrap(plan!)
        data.removeLast()
        XCTAssertThrowsError(try TravelFile.read(data, PublishedPlan.self))
        var bad = plan!
        bad.revision = 0
        XCTAssertThrowsError(try phone.install(bad))
        XCTAssertEqual(try phone.localPlans().first?.revision, plan.revision)
    }
}
