import XCTest

@testable import TripCore

extension JourneyTests {
    func testMoveAcrossDaysPreservesDetailsAndDateOfSpending() throws {
        let a = plan.days[0].id
        let b = plan.days[1].id
        let rows = try phone.state(plan).itinerary(a)
        let x = rows[1]
        var changes = StopChanges(x)
        changes.duration = 95
        changes.fixed = 610
        changes.note = "西门"
        try phone.editStop(phone.state(plan), x, title: x.title, day: a, index: 1, changes: changes)
        try phone.writeNote(phone.state(plan), note: JournalNote(text: "集合"), day: a, station: x.id)
        let member = plan.members[0].id
        try phone.record(
            phone.state(plan),
            bill: Bill(amount: 1200, currency: "CNY", payer: member, category: "门票", shares: [member: 1200]), day: a,
            station: x.id)
        try phone.add(phone.state(plan), day: b, title: "饭店")
        let before = try phone.state(plan)
        let m = before.itinerary(a)[1]
        try phone.moveStop(before, m, day: b, index: 0)
        let after = try phone.state(plan)
        XCTAssertEqual(after.itinerary(b).map(\.title), [x.title, "饭店"])
        XCTAssertEqual(after.itinerary(a).map(\.title), [rows[0].title, rows[2].title])
        XCTAssertEqual(after.itinerary(b)[0].changes, changes)
        XCTAssertEqual(after.bills.first?.day, a)
        XCTAssertEqual(after.notes.first?.station, x.id)
        XCTAssertEqual(after.legs(a).first?.from, rows[0].id)
        XCTAssertEqual(after.legs(a).first?.to, rows[2].id)
        XCTAssertEqual(after.legs(b).first?.from, x.id)
        try phone.undoMove(after, previous: before, item: m)
        let undone = try phone.state(plan)
        XCTAssertEqual(undone.itinerary(a), before.itinerary(a))
        XCTAssertEqual(undone.itinerary(b), before.itinerary(b))
        try mac.merge(undone.events, plan: plan)
        XCTAssertEqual(try mac.state(plan).itinerary(a), before.itinerary(a))
    }
    func testAddAtBothEndsShiftParkAndRestore() throws {
        let a = plan.days[0].id
        try phone.add(phone.state(plan), day: a, title: "早餐", first: true)
        try phone.add(phone.state(plan), day: a, title: "晚饭")
        let initial = try phone.state(plan)
        XCTAssertEqual(initial.itinerary(a).map(\.title), ["早餐", "寺", "桥", "茶室", "晚饭"])
        let row = initial.itinerary(a)[0]
        try phone.moveStop(initial, row, day: a, index: 2)
        let sorted = try phone.state(plan)
        XCTAssertEqual(sorted.itinerary(a)[2].id, row.id)
        XCTAssertEqual(sorted.events.count, initial.events.count + 1)
        try phone.park(sorted, sorted.itinerary(a)[2])
        let parked = try phone.state(plan)
        XCTAssertFalse(parked.itinerary(a).contains { $0.id == row.id })
        let saved = try XCTUnwrap(phone.favorites([]).first { $0.name == "早餐" })
        try phone.add(parked, day: a, title: saved.name, place: saved, first: true)
        let restored = try phone.state(plan)
        XCTAssertEqual(restored.itinerary(a)[0].id, row.id)
        XCTAssertEqual(restored.itinerary(a).count, 5)
        try mac.merge(restored.events, plan: plan)
        XCTAssertEqual(try mac.places().filter { $0.name == "早餐" }.count, 1)
        XCTAssertEqual(try mac.state(plan).itinerary(a).first?.title, "早餐")
        XCTAssertThrowsError(try phone.moveStop(restored, row, day: a, index: 6))
    }
    func testFavoritesAcrossTripsAndMapBounds() throws {
        let p = try Place.favorite(
            name: "甲", city: "南京", category: "餐饮", address: "东门", point: Point(32.04, 118.82, "MapKit", "Apple"))
        let other = try Place.favorite(
            name: "乙", city: "南京", category: "景点", address: "", point: Point(32.06, 118.82, "WGS84", "GPS"))
        let outside = try Place.favorite(
            name: "甲", city: "上海", category: "美食", address: "", point: Point(31.2, 121.4, "MapKit", "Apple"))
        let unknown = try Place.favorite(name: "街角", city: "南京", category: "美食", address: "", point: nil)
        for place in [p, other, outside, unknown] { try phone.collect(phone.state(plan), place: place) }
        let another = try mac.saveTrip(
            name: "旅行二", start: "2027-06-02", end: "2027-06-02", cities: [Destination("南京", days: 1)], members: ["我"])
        let otherPlan = try mac.plan(another)
        try phone.install(otherPlan)
        let list = try phone.favorites([otherPlan])
        XCTAssertTrue(list.contains(p))
        let window = MapWindow(lat: 32.05, lon: 118.8, height: 0.2, width: 0.2)
        XCTAssertEqual(window.candidates(list, categories: ["美食"], excluding: []), [p])
        XCTAssertEqual(window.candidates(list, categories: ["美食", "景点"], excluding: []).count, 2)
        let state = try phone.state(otherPlan)
        XCTAssertTrue(state.events.isEmpty)
        try phone.add(state, day: otherPlan.days[0].id, title: p.name, place: p)
        let rows = try phone.state(otherPlan).itinerary(otherPlan.days[0].id)
        XCTAssertEqual(window.candidates(list, categories: ["美食"], excluding: rows), [])
        XCTAssertTrue(MapWindow(lat: 0, lon: 179.9, height: 3, width: 1).contains(0, -179.9))
    }

    func testGlobalLibraryWithoutPublishingOtherTrips() async throws {
        let second = try mac.saveTrip(
            name: "不应出现在收藏文件中", start: "2027-05-01", end: "2027-05-01", cities: [Destination("南京", days: 1)],
            members: ["家人"])
        let p = try mac.savePlace(
            trip: second, name: "东门", city: "南京", category: "机位", point: Point(32, 118, "GCJ02", "AMap"))
        let cloud = MemoryBox()
        let s = try mac.plan(plan.id)
        let _ = try await mac.exchangeLibrary(for: s, publish: true, cloud: cloud)
        let keys = try await cloud.list()
        XCTAssertEqual(keys.count, 1)
        XCTAssertTrue(keys.first?.hasPrefix("tt1_library_") == true)
        let n = try await phone.exchangeLibrary(for: plan, publish: false, cloud: cloud)
        XCTAssertEqual(n, 4)
        XCTAssertEqual(try phone.localPlans().map(\.id), [plan.id])
        XCTAssertTrue(try phone.favorites([plan]).contains { $0.id == p })
        XCTAssertEqual(try phone.state(plan).events.count, 0)
        try await cloud.put(keys[0], data: Data("bad".utf8))
        do {
            _ = try await phone.exchangeLibrary(for: plan, publish: false, cloud: cloud)
            XCTFail("应拒绝损坏的收藏文件")
        } catch {}
        XCTAssertTrue(try phone.favorites([plan]).contains { $0.id == p })
    }

    func testFavoriteHighlightsRequireApprovalAndTravelWithTheLibrary() async throws {
        var place = Proposal(place: "朝阳楼", city: "南京", category: "美食")
        place.highlights = ["院子座位", "素面"]
        let proposal = try mac.submitPlan(trip: plan.id, title: "美食推荐", request: "tips", items: [place])
        XCTAssertFalse(try mac.places().contains { $0.name == "朝阳楼" })
        let rows = try mac.items(proposal.id)
        let draft = try mac.preview([Decision(rows[0].id)], items: rows)
        XCTAssertEqual(draft.proposed.places.first { $0.name == "朝阳楼" }?.highlights, place.highlights)
        try mac.adopt(draft)
        let current = try mac.plan(plan.id)
        let cloud = MemoryBox()
        _ = try await mac.exchangeLibrary(for: current, publish: true, cloud: cloud)
        _ = try await phone.exchangeLibrary(for: plan, publish: false, cloud: cloud)
        XCTAssertEqual(try phone.favorites([plan]).first { $0.name == "朝阳楼" }?.highlights, place.highlights)
        place.highlights = ["1", "2", "3", "4"]
        XCTAssertThrowsError(try mac.submitPlan(trip: plan.id, title: "超限", request: "many", items: [place]))
    }
}
