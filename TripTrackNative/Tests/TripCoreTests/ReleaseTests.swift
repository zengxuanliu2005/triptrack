import GRDB
import XCTest

@testable import TripCore

extension CoreTests {
    func testTwoGuidesNeedExplicitMergeAndKeepBothCitations() throws {
        let b = try store.createBatch(trip: trip, source: "两个来源")
        let ids = try store.propose(
            batch: b,
            proposals: ["a", "b"].map {
                Proposal(place: "测试咖啡店", city: "上海", category: "美食", url: "https://example.org/" + $0, day: days[0].id)
            })
        try store.submit(batch: b, request: "example")
        let shown = try store.pending(trip)
        let choices = ids.map { Decision($0) }
        XCTAssertThrowsError(try store.decide(choices, preview: shown))
        XCTAssertThrowsError(
            try store.decide(
                [Decision(ids[0]), Decision(ids[1], location: Point(30, 110, "GCJ02", "manual"))], preview: shown,
                combineSources: true))
        XCTAssertEqual(try count("place_sources"), 0)
        try store.decide(choices, preview: shown, combineSources: true)
        try store.decide(choices, preview: shown, combineSources: true)
        XCTAssertEqual(try store.stops(day: days[0].id).count, 1)
        XCTAssertEqual(try count("place_sources"), 2)
        XCTAssertEqual(try count("applied_proposals"), 2)
    }
    func testEmergencySheetEscapesExternalTextAndKeepsNotesPrivate() throws {
        let day = days[0].id
        let address = "<img src=x onerror=alert(1)>"
        let place = try store.savePlace(
            trip: trip, name: "A&B <地点>", city: "上海", category: "餐厅", address: address,
            point: Point(31, 121, "GCJ02", "manual"))
        try store.insert(trip: trip, day: day, place: place)
        try store.insert(trip: trip, day: day, place: places[0])
        let last = try store.stops(day: day)[1]
        try store.edit(last, duration: 45, fixed: nil, mode: .walk, manual: nil, previous: nil, note: "私人备注<script>")
        let before = try count("change_log")
        let t = try XCTUnwrap(store.trips().first)
        let out = try TravelSheet.render(store: store, trip: t)
        XCTAssertTrue(out.contains("A&amp;B &lt;地点&gt;"))
        XCTAssertFalse(out.contains(address))
        XCTAssertFalse(out.contains("私人备注"))
        XCTAssertTrue(out.contains("路程待定"))
        XCTAssertTrue(out.contains("https://uri.amap.com/navigation"))
        XCTAssertTrue(out.contains("https://uri.amap.com/search"))
        XCTAssertTrue(out.contains("2028-03-01"))
        let notes = try TravelSheet.render(store: store, trip: t, includeNotes: true)
        XCTAssertTrue(notes.contains("私人备注&lt;script&gt;"))
        XCTAssertFalse(notes.contains("<script"))
        XCTAssertEqual(try count("change_log"), before)
    }
    func testUndatedCityAllocationSurvivesReopen() throws {
        let cities = [Destination("南京", days: 4), Destination("上海", days: 2)]
        let id = try store.saveTrip(name: "先选城市", start: "", end: "", cities: cities, members: ["我"])
        let reopened = try Store(home: dir)
        XCTAssertEqual(try reopened.destinations(id), cities)
        XCTAssertTrue(try reopened.days(id).isEmpty)
        _ = try reopened.saveTrip(
            id: id, name: "定下日期", start: "2027-02-25", end: "2027-03-02", cities: reopened.destinations(id),
            members: ["我"])
        XCTAssertEqual(try reopened.days(id).map(\.city), ["南京", "南京", "南京", "南京", "上海", "上海"])
    }

    func testRejectUnrelatedProposalFieldsAndInvalidTimes() {
        for bad in [
            #"{"kind":"place","city":"南京","name":"树","reference":"ignored"}"#,
            #"{"kind":"booking","category":"flight","name":"航班","start":"2027-02-30T12:00:00Z","end":"2027-04-01T10:00:00Z"}"#,
            #"{"kind":"booking","category":"hotel","name":"酒店","start":"2027-02-03T12:00:00Z","end":"2027-04-01T10:00:00Z","itemId":"11111111-1111-1111-1111-111111111111"}"#,
            #"{"kind":"place","city":"南京","name":"树","url":"https:///empty-host"}"#,
        ] {
            XCTAssertThrowsError(try Proposal.decode(Data(bad.utf8)))
        }
    }

    func testShiftAcrossDaysKeepsItemAndManualLegDoesNotFollowNewMode() throws {
        let id = days[0].id
        let first = try store.insert(trip: trip, day: id, place: places[0])
        _ = try store.insert(trip: trip, day: id, place: places[1])
        let item = try store.stops(day: id)[1]
        try store.edit(item, duration: 45, fixed: nil, mode: .walk, manual: 35, previous: first, note: "")
        let changed = try store.stops(day: id)[1]
        try store.edit(changed, duration: 45, fixed: nil, mode: .drive, manual: nil, previous: first, note: "")
        let before = try store.stops(day: id)
        XCTAssertNil(before[1].manualMinutes)
        let countBefore = try count("change_log")
        try store.move(before[1], day: days[1].id, before: nil)
        XCTAssertEqual(try count("change_log"), countBefore + 1)
        XCTAssertEqual(try store.stops(day: days[1].id).first?.id, item.id)
    }
}
