import XCTest

@testable import TripCore

extension JourneyTests {
    func testUndoDeletedStopRestoresItsWholeGroupAfterRestart() throws {
        let day = plan.days[0].id
        let start = try phone.state(plan)
        let row = try XCTUnwrap(start.itinerary(day).first)
        let a = plan.members[0].id
        let bill = Bill(amount: 2501, currency: "CNY", payer: a, category: "餐饮", shares: [a: 2501])
        let refund = Bill(amount: 300, currency: "CNY", payer: a, category: "餐饮", kind: .refund, shares: [a: 300])
        let source = try self.photo(11)
        let photo = try Photo.inspect(source)
        try phone.hold(source, photo: photo)
        let note = JournalNote(text: "沿河散步", photos: [photo])
        try phone.writeNote(start, note: note, day: day, station: row.id)
        try phone.record(phone.state(plan), bill: bill, day: day, station: row.id)
        try phone.record(phone.state(plan), bill: refund, day: day, station: row.id)
        try phone.mark(phone.state(plan), row, .done)
        let before = try phone.state(plan)
        try phone.removeStop(before, row, keepRecords: false)
        let deleted = try phone.state(plan)
        XCTAssertTrue(deleted.notes.isEmpty && deleted.bills.isEmpty && deleted.photos.isEmpty)
        try mac.merge(deleted.events, plan: plan)

        phone = nil
        phone = try Store(home: root.appendingPathComponent("Phone"))
        let state = try phone.state(plan)
        let action = try XCTUnwrap(phone.undoHint(state))
        let preview = try action.preview(in: state)
        for part in [row.title, "1 张照片", "1 条备注", "2 笔消费"] {
            XCTAssertTrue(preview.contains(part), preview)
        }
        try phone.undo(state, action: action)
        let restored = try phone.state(plan)
        XCTAssertEqual(try Photo.inspect(phone.localOriginal(photo)), photo)
        XCTAssertThrowsError(try mac.merge(Array(restored.events.dropLast()), plan: plan))
        XCTAssertTrue(try mac.state(plan).notes.isEmpty)
        try mac.merge(restored.events, plan: plan)
        try mac.merge(restored.events, plan: plan)
        for copy in [restored, try mac.state(plan)] {
            XCTAssertEqual(copy.itinerary(day), before.itinerary(day))
            XCTAssertEqual(copy.notes.compactMap(\.note?.id), [note.id])
            XCTAssertEqual(Set(copy.bills.compactMap(\.bill?.id)), [bill.id, refund.id])
            XCTAssertEqual(copy.photos, [photo])
            XCTAssertEqual(copy.totals["CNY"]?.net, 2201)
            XCTAssertEqual(copy.visit(row.id)?.state, .done)
            XCTAssertTrue(copy.conflicts.isEmpty)
            try Store.validateStream(copy.events, plan: copy.plan)
        }
        XCTAssertThrowsError(try phone.undo(restored, action: action))
    }

    func testLegacyRemovalUsesWholeBatchAndDoesNotRestoreOtherBills() throws {
        let day = plan.days[0].id
        let start = try phone.state(plan)
        let row = try XCTUnwrap(start.itinerary(day).first)
        let note = JournalNote(text: "上车点")
        try phone.writeNote(start, note: note, day: day, station: row.id)
        try phone.removeStop(phone.state(plan), row, keepRecords: false)
        let removed = try phone.state(plan)
        let head = try XCTUnwrap(removed.heads["replace/" + row.id]?.first)
        let partial = HistoryAction(
            id: head.id, title: "撤销移除", returnDay: day, originals: [head.id], tips: [head.key: head.id])
        try phone.saveMeta(Store.historyKey(removed, phone.deviceID), [partial])
        let bill = Bill(
            amount: 100, currency: "CNY", payer: plan.members[0].id, category: "餐饮",
            shares: [plan.members[0].id: 100])
        try phone.record(removed, bill: bill, day: day, station: nil)
        let current = try phone.state(plan)
        XCTAssertThrowsError(try phone.undo(current, action: partial))
        let full = try XCTUnwrap(phone.undoHint(current))
        XCTAssertTrue(try full.preview(in: current).contains("1 条备注"))
        XCTAssertFalse(try full.preview(in: current).contains("笔消费"))
        try phone.undo(current, action: full)
        let restored = try phone.state(plan)
        XCTAssertEqual(restored.notes.first?.note?.id, note.id)
        XCTAssertEqual(restored.bills.compactMap(\.bill?.id), [bill.id])
    }

    func testStopUndoRejectsLaterRecordEditsButRespectsKeptRecords() throws {
        let day = plan.days[0].id
        let start = try phone.state(plan)
        let row = try XCTUnwrap(start.itinerary(day).first)
        var note = JournalNote(text: "原始")
        try phone.writeNote(start, note: note, day: day, station: row.id)
        try phone.removeStop(phone.state(plan), row, keepRecords: true)
        let kept = try phone.state(plan)
        let keepAction = try XCTUnwrap(phone.undoHint(kept))
        note.text = "独立编辑"
        try phone.writeNote(kept, note: note, day: day, station: row.id)
        try phone.undo(phone.state(plan), action: keepAction)
        let active = try phone.state(plan)
        XCTAssertEqual(active.notes.first?.note?.text, "独立编辑")

        try phone.removeStop(active, row, keepRecords: false)
        let removed = try phone.state(plan)
        let stale = try XCTUnwrap(phone.undoHint(removed))
        try mac.merge(removed.events, plan: plan)
        note.text = "Mac 修改"
        try mac.writeNote(mac.state(plan), note: note, day: day, station: row.id)
        try phone.merge(mac.state(plan).events, plan: plan)
        let changed = try phone.state(plan)
        XCTAssertThrowsError(try stale.preview(in: changed))
        XCTAssertThrowsError(try phone.undo(changed, action: stale))
        XCTAssertNil(try phone.undoHint(changed))
        let final = try phone.state(plan)
        XCTAssertEqual(final.events.count, changed.events.count)
        XCTAssertEqual(final.notes.first?.note?.text, "Mac 修改")
        XCTAssertTrue(final.stop(row.id)?.withdrawn == true)
    }

    func testRetainedStopMemoReturnsOnceAndDoesNotUndoAnEditedCopy() throws {
        let day = plan.days[0].id
        let start = try phone.state(plan)
        let row = try XCTUnwrap(start.itinerary(day).first)
        var edit = StopChanges(row)
        edit.note = "留票"
        try phone.editStop(start, row, title: row.title, day: day, index: 0, changes: edit)
        let edited = try phone.state(plan)
        let revised = try XCTUnwrap(edited.stop(row.id))
        try phone.removeStop(edited, revised)
        let removed = try phone.state(plan)
        let action = try XCTUnwrap(phone.undoHint(removed))
        XCTAssertEqual(removed.notes.first?.note?.text, "留票")
        try phone.undo(removed, action: action)
        let restored = try phone.state(plan)
        XCTAssertEqual(restored.stop(row.id)?.memo, "留票")
        XCTAssertTrue(restored.notes.isEmpty)

        try phone.removeStop(restored, revised)
        let next = try phone.state(plan)
        let target = try XCTUnwrap(phone.undoHint(next))
        var note = try XCTUnwrap(next.notes.first?.note)
        note.text = "改过的内容"
        try phone.writeNote(next, note: note, day: day, station: row.id)
        let latest = try phone.state(plan)
        XCTAssertThrowsError(try phone.undo(latest, action: target))
        XCTAssertEqual(try phone.state(plan).notes.first?.note?.text, note.text)
    }

    func testReplacementPreservesTheSelectedFavoriteWithoutCoordinates() throws {
        let day = plan.days[0].id
        let state = try phone.state(plan)
        let row = try XCTUnwrap(state.itinerary(day).first)
        let other = try XCTUnwrap(plan.places.first { $0.name == "桥" })
        try phone.replace(state, row, with: other)
        let updated = try XCTUnwrap(phone.state(plan).stop(row.id))
        XCTAssertEqual(updated.placeRef, other.id)
        XCTAssertTrue(other.matches(updated))
    }
}
