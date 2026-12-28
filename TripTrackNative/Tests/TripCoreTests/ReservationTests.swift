import Foundation
import XCTest

@testable import TripCore

extension JourneyTests {
    func reservation(_ type: String, _ start: String, _ end: String, schedule: Bool) throws -> Proposal {
        let origin = type == "hotel" ? "东山酒店" : type == "train" ? "京都站" : "大阪机场 T1"
        let to = type == "train" ? "奈良站" : "上海浦东 T2"
        var fields: [String: Any] = [
            "kind": "booking", "category": type, "name": type + " 01", "start": start, "end": end,
            "origin": ["name": origin, "city": "京都"], "schedule": schedule,
        ]
        if type != "hotel" { fields["destination"] = ["name": to, "city": type == "train" ? "奈良" : "上海"] }
        return try Proposal.decode(JSONSerialization.data(withJSONObject: fields))
    }
    func testOvernightProposalIsolatedAndRecoverable() throws {
        let agent = try Store(home: mac.directory, agent: true)
        let flight = try reservation("flight", "2027-04-05T23:00:00+09:00", "2027-04-06T06:30:00+08:00", schedule: true)
        let hotel = try reservation("hotel", "2027-04-06T14:00:00+08:00", "2027-04-08T11:00:00+08:00", schedule: true)
        let b = try agent.submitPlan(trip: plan.id, title: "少走路", request: "sample-1", items: [flight, hotel])
        XCTAssertEqual(
            try agent.submitPlan(trip: plan.id, title: "少走路", request: "sample-1", items: [flight, hotel]).id, b.id)
        XCTAssertThrowsError(try agent.submitPlan(trip: plan.id, title: "改动", request: "sample-1", items: [hotel]))
        let rows = try mac.items(b.id)
        XCTAssertEqual(rows.count, 2)
        let choices = rows.map { Decision($0.id) }
        XCTAssertThrowsError(try agent.preview(choices, items: rows))
        let trial = try mac.preview(choices, items: rows)
        XCTAssertEqual(trial.proposed.reservations?.count, 2)
        XCTAssertEqual(try mac.reservations(plan.id).count, 0)
        XCTAssertEqual(try mac.pending(plan.id).count, 2)
        let first = plan.days[0].id
        let second = plan.days[1].id
        XCTAssertEqual(trial.proposed.planned(first).last?.fixedMinute, 1380)
        XCTAssertEqual(trial.proposed.planned(second).first?.fixedMinute, 390)
        XCTAssertEqual(trial.proposed.planned(second).count, 2)
        try mac.adopt(trial)
        XCTAssertThrowsError(try mac.adopt(trial))
        let approved = try mac.plan(plan.id)
        XCTAssertEqual(approved.reservations?.count, 2)
        let state = try mac.state(approved)
        XCTAssertTrue(state.suggestions(first)[0].added(in: state))
        XCTAssertTrue(state.suggestions(second).allSatisfy { $0.added(in: state) })
        let restored = try mac.recover(TravelFile.wrap(JourneyBackup(state)))
        let copy = try mac.plan(restored)
        try copy.validate()
        XCTAssertEqual(copy.reservations?.count, 2)
        XCTAssertEqual(copy.stops.filter { $0.bookingId != nil }.count, 3)
        XCTAssertEqual(try mac.pending(plan.id).count, 0)
    }
    func testMidnightArrivalStartsBeforeTourWithoutFalseDelay() throws {
        let trip = try reservation("train", "2027-04-06T23:10:00+09:00", "2027-04-07T00:50:00+09:00", schedule: true)
        let batch = try mac.submitPlan(trip: plan.id, title: "跨夜列车", request: "late-train", items: [trip])
        let items = try mac.items(batch.id)
        let preview = try mac.preview(items.map { Decision($0.id) }, items: items).proposed
        let day = preview.days[2].id
        let rows = preview.planned(day)
        let arrival = try XCTUnwrap(rows.first)
        XCTAssertEqual(arrival.originType, "booking1")
        let slot = try XCTUnwrap(schedule(rows, start: 540, routes: [:]).first)
        XCTAssertEqual(slot.arrive, 50)
        XCTAssertEqual(slot.late, 0)
        XCTAssertEqual(slot.depart, 65)
        let live = TravelState(plan: preview)
        let field = live.itinerary(day)
        let time = try XCTUnwrap(live.timings(field, start: 540, estimates: [:])[arrival.id])
        XCTAssertEqual(time.late, 0)
        XCTAssertEqual(time.departure, slot.depart)
        let prior = try XCTUnwrap(preview.planned(preview.days[1].id).first)
        XCTAssertGreaterThan(schedule([prior, arrival], start: 540, routes: [:])[1].late, 0)
        var ordinary = arrival
        ordinary.bookingId = nil
        ordinary.originType = nil
        XCTAssertEqual(schedule([ordinary], start: 540, routes: [:])[0].late, 490)
    }

    func testTrainQuickAddIsAtomicAndDoesNotDuplicate() throws {
        let train = try reservation("train", "2027-04-07T10:00:00+09:00", "2027-04-07T11:45:00+09:00", schedule: false)
        let b = try mac.submitPlan(trip: plan.id, title: "高铁订单", request: "sample-train", items: [train])
        let items = try mac.items(b.id)
        try mac.adopt(mac.preview([Decision(items[0].id)], items: items))
        let p = try mac.plan(plan.id)
        try phone.install(TravelFile.read(TravelFile.wrap(p), PublishedPlan.self))
        let day = p.days[2].id
        let before = try phone.state(p)
        let both = before.suggestions(day)
        XCTAssertEqual(both.map(\.place.name), ["京都站", "奈良站"])
        try phone.addTickets(before, both)
        let after = try phone.state(p)
        XCTAssertEqual(after.itinerary(day).map(\.fixed), [600, 705])
        XCTAssertThrowsError(try phone.addTickets(after, both))
        XCTAssertThrowsError(try mac.merge(Array(after.events.prefix(1)), plan: p))
        try mac.merge(after.events, plan: p)
        XCTAssertEqual(try mac.state(p).itinerary(day).count, 2)
        let second = try mac.submitPlan(trip: p.id, title: "相同订单", request: "other", items: [train])
        let repeated = try mac.items(second.id)
        XCTAssertThrowsError(try mac.preview([Decision(repeated[0].id)], items: repeated))
    }
    func testStalePlanAndEndpointGuards() throws {
        let hotel = try reservation("hotel", "2027-04-05T16:00:00+09:00", "2027-04-06T11:00:00+09:00", schedule: true)
        let b = try mac.submitPlan(trip: plan.id, title: "酒店", request: "test", items: [hotel])
        let items = try mac.items(b.id)
        let preview = try mac.preview([Decision(items[0].id)], items: items)
        try mac.start(plan.days[0], minute: 640)
        XCTAssertThrowsError(try mac.adopt(preview))
        XCTAssertEqual(try mac.reservations(plan.id).count, 0)
        let raw =
            #"{"kind":"booking","category":"hotel","name":"酒店","origin":{"city":"南京","name":"酒店","latitude":2},"start":"2027-04-05T17:00:00+08:00","end":"2027-04-08T12:00:00+08:00"}"#
        XCTAssertThrowsError(try Proposal.decode(Data(raw.utf8)))
        let bad = try reservation("flight", "2027-04-11T22:00:00+09:00", "2027-04-12T04:00:00+09:00", schedule: true)
        XCTAssertThrowsError(try mac.submitPlan(trip: plan.id, title: "越界", request: "bad", items: [hotel, bad]))
        XCTAssertEqual(try mac.batches(plan.id).count, 1)
    }
    func testFeasibleRouteUsesDirectedTimeWindowsAndNeverFakesMissingEdges() throws {
        let inputs = [
            RouteRequest.Visit(id: "hotel", duration: 5), .init(id: "tea", duration: 25, earliest: 600),
            .init(id: "museum", duration: 30, latestEnd: 590), .init(id: "station", duration: 15, latestEnd: 700),
        ]
        let r = RouteRequest(
            start: 530, visits: inputs,
            minutes: [[0, 8, 12, nil], [3, 0, 5, 22], [3, 10, 0, 7], [nil, nil, nil, 0]], first: "hotel",
            last: "station")
        let s = try r.solve()
        XCTAssertEqual(s.order, ["hotel", "museum", "tea", "station"])
        XCTAssertEqual(s.arrivals, [530, 547, 600, 647])
        XCTAssertEqual(s.travel, 44)
        XCTAssertEqual(s.finish, 662)
        let bad = RouteRequest(
            start: 530, visits: inputs, minutes: Array(repeating: Array(repeating: nil, count: 4), count: 4))
        XCTAssertThrowsError(try bad.solve())
    }

    func testVerifiedLegsAreDirectionalAndExpireAfterEdits() throws {
        let p = Point(32, 118, "GCJ02", "AMap")
        let q = Point(32.3, 118.1, "GCJ02", "AMap")
        let a = try mac.savePlace(trip: plan.id, name: "花园", city: "南京", category: "机位", point: p)
        let b = try mac.savePlace(trip: plan.id, name: "美术馆", city: "南京", category: "景点", point: q)
        let places = try mac.places()
        let now = Date()
        let fact = try XCTUnwrap(
            RouteFact(
                from: places.first { $0.id == a }!, to: places.first { $0.id == b }!, mode: .walk,
                leg: Leg(minutes: 20), checkedAt: now))
        try mac.saveMeta("route-preview/" + plan.id, [fact])
        let agent = try Store(home: mac.directory, agent: true)
        XCTAssertEqual(try agent.routeFacts(plan.id, now: now.addingTimeInterval(599)).first?.source, "AMap")
        XCTAssertEqual(try agent.routeFacts(plan.id, now: now.addingTimeInterval(599)).first?.from, a)
        XCTAssertTrue(try agent.routeFacts(plan.id, now: now.addingTimeInterval(600)).isEmpty)
        try mac.locate(a, point: q, address: "新入口")
        XCTAssertTrue(try agent.routeFacts(plan.id, now: now.addingTimeInterval(5)).isEmpty)
    }

    func testKnownFavoriteAndPartialAdoptionDoNotMixTrips() throws {
        let origin = try mac.savePlace(trip: plan.id, name: "食堂", city: "京都", category: "美食", address: "南门")
        try mac.savePlace(trip: plan.id, name: "食堂", city: "京都", category: "美食", address: "北门")
        var p = Proposal(place: "食堂", city: "京都", category: "美食", day: plan.days[1].id)
        p.placeId = origin
        let agent = try Store(home: mac.directory, agent: true)
        var mismatch = p
        mismatch.address = "北门"
        XCTAssertThrowsError(
            try agent.submitPlan(trip: plan.id, title: "错误分店", request: "bad-branch", items: [mismatch]))
        let second = Proposal(place: "书店", city: "京都", category: "购物", day: plan.days[2].id)
        let b = try agent.submitPlan(trip: plan.id, title: "文艺路线", request: "by-day", items: [p, second])
        let items = try mac.items(b.id)
        let trial = try mac.preview([Decision(items[0].id, merge: origin)], items: items)
        XCTAssertEqual(trial.proposed.planned(plan.days[1].id).first?.placeId, origin)
        XCTAssertTrue(trial.proposed.planned(plan.days[2].id).isEmpty)
        try mac.adopt(trial)
        XCTAssertEqual(try mac.pending(plan.id).map(\.id), [items[1].id])
    }
}
