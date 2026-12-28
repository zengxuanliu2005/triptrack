import XCTest

@testable import TripCore

extension JourneyTests {
    func testTripUndoAcrossDaysSurvivesRestartAndKeepsBills() throws {
        let a = plan.days[0].id
        let b = plan.days[1].id
        let original = try phone.state(plan)
        let row = original.itinerary(a)[1]
        try phone.moveStop(original, row, day: b, index: 0)
        let moved = try phone.state(plan)
        let tip = try XCTUnwrap(phone.undoHint(moved))
        XCTAssertEqual(tip.returnDay, a)
        let preview = try tip.preview(in: moved)
        XCTAssertTrue(preview.contains("04/05") && preview.contains("04/06") && preview.contains("第 2 站"))
        XCTAssertEqual(try phone.state(plan).events.count, moved.events.count)
        let member = plan.members[0].id
        try phone.record(
            moved, bill: Bill(amount: 200, currency: "CNY", payer: member, category: "餐饮", shares: [member: 200]),
            day: b, station: row.id)
        try phone.writeNote(phone.state(plan), note: JournalNote(text: "午饭"), day: b, station: row.id)
        phone = nil
        phone = try Store(home: root.appendingPathComponent("Phone"))
        try phone.undo(phone.state(plan), action: tip)
        let end = try phone.state(plan)
        XCTAssertEqual(end.itinerary(a), original.itinerary(a))
        XCTAssertTrue(end.itinerary(b).isEmpty)
        XCTAssertEqual(end.totals["CNY"]?.net, 200)
        XCTAssertEqual(end.notes.count, 1)
        XCTAssertNil(try phone.undoHint(end))
        XCTAssertThrowsError(try phone.undo(end, action: tip))
        try mac.merge(end.events, plan: plan)
        XCTAssertNil(try mac.undoHint(mac.state(plan)))
        XCTAssertEqual(try mac.state(plan).itinerary(a), original.itinerary(a))
    }
    func testUndoMultipleMovesSkipAndRemovalInReverse() throws {
        let d = plan.days[0].id
        let s = try phone.state(plan)
        let row = s.itinerary(d)[1]
        try phone.shift(s, row, by: 1)
        try phone.shift(phone.state(plan), phone.state(plan).itinerary(d)[2], by: -2)
        let latest = try phone.state(plan).itinerary(d)[0]
        try phone.mark(phone.state(plan), latest, .skipped)
        try phone.removeStop(phone.state(plan), latest)
        for _ in 0..<4 {
            let state = try phone.state(plan)
            try phone.undo(state, action: XCTUnwrap(phone.undoHint(state)))
        }
        let final = try phone.state(plan)
        XCTAssertEqual(final.itinerary(d), s.itinerary(d))
        XCTAssertNil(final.visit(row.id))
        XCTAssertNil(try phone.undoHint(final))
    }
    func testArchiveAndTrashAreLocalAndRecoverable() throws {
        let day = plan.days[0].id
        let state = try phone.state(plan)
        try phone.mark(state, state.itinerary(day)[0], .done)
        try phone.classify(plan.id, as: .archived)
        XCTAssertEqual(try phone.shelf()[plan.id], .archived)
        XCTAssertTrue(try mac.shelf().isEmpty)
        try phone.classify(plan.id, as: .trash)
        XCTAssertEqual(try phone.shelf()[plan.id], .trash)
        try phone.classify(plan.id, as: .active)
        XCTAssertEqual(try phone.localPlans().count, 1)
        XCTAssertEqual(try phone.state(plan).events.count, 1)
    }
    func testSwipeThresholdsRejectDiagonalAndFlick() {
        func swipe(_ x: Double, _ y: Double = 0, card: Bool = true)
            -> SwipeResult
        {
            SwipeResult.evaluate(card: card, width: 360, x: x, y: y)
        }
        for width in [320.0, 360, 390, 430, 1024] {
            for distance in [0.68, 1.0, 2.0] {
                let dx = distance * width
                XCTAssertEqual(SwipeResult.evaluate(card: true, width: width, x: dx, y: 0), .revealSkip)
                XCTAssertEqual(SwipeResult.evaluate(card: true, width: width, x: -dx, y: 0), .revealDelete)
            }
        }
        XCTAssertEqual(swipe(40), .cancel)
        XCTAssertEqual(swipe(220, 140), .cancel)
        XCTAssertEqual(swipe(-300), .revealDelete)
        XCTAssertEqual(swipe(300), .revealSkip)
        XCTAssertEqual(swipe(-180), .revealDelete)
        XCTAssertEqual(swipe(180), .revealSkip)
        XCTAssertEqual(swipe(260), .revealSkip)
        XCTAssertEqual(swipe(-260), .revealDelete)
        XCTAssertEqual(swipe(360), .revealSkip)
        XCTAssertEqual(swipe(-360), .revealDelete)
        XCTAssertEqual(swipe(150, card: false), .previousDay)
        XCTAssertEqual(swipe(-150, card: false), .nextDay)
    }
}
