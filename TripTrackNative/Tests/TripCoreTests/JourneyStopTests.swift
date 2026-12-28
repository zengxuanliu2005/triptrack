import XCTest

@testable import TripCore

extension JourneyTests {
    func testStopEditDoesNotMoveOriginalOrCarryOldRoutes() throws {
        let day = plan.days[0].id
        let other = plan.days[1].id
        let s = try phone.state(plan)
        let rows = s.itinerary(day)
        let old = rows[1]
        var changes = StopChanges(old)
        changes.duration = 90
        changes.fixed = 620
        changes.mode = .taxi
        changes.note = "正门"
        try phone.editStop(s, old, title: "新地点", day: day, index: 0, changes: changes)
        let updated = try phone.state(plan)
        let item = updated.itinerary(day)[0]
        XCTAssertEqual(item.id, old.id)
        XCTAssertEqual(item.mode, .taxi)
        XCTAssertNil(item.point)
        XCTAssertEqual(updated.original(old.id), old)
        XCTAssertEqual(updated.timings([item], start: 650, estimates: [:])[old.id]?.late, 30)
        XCTAssertEqual(updated.timings([item], start: 650, estimates: [:])[old.id]?.departure, 740)
        XCTAssertNil(updated.timings([item, rows[0]], start: 650, estimates: [:])[rows[0].id]?.arrival)
        changes.fixed = nil
        try phone.editStop(updated, item, title: item.title, day: other, index: 0, changes: changes)
        let moved = try phone.state(plan)
        XCTAssertEqual(moved.itinerary(day).map(\.id), [rows[0].id, rows[2].id])
        XCTAssertNil(moved.itinerary(other)[0].fixed)
        XCTAssertThrowsError(try phone.removeStop(moved, old))
        try mac.merge(moved.events, plan: plan)
        XCTAssertEqual(try mac.state(plan).itinerary(other)[0].memo, "正门")
        XCTAssertEqual(try mac.stops(day: day), plan.planned(day))
        XCTAssertTrue(try mac.state(plan).conflicts.isEmpty)
    }

    func testOccurrenceRemovalPreservesRecordsByDefault() throws {
        let day = plan.days[0].id
        let initial = try phone.state(plan)
        let row = initial.itinerary(day)[0]
        var edit = StopChanges(row)
        edit.note = "东门集合"
        try phone.editStop(initial, row, title: row.title, day: day, index: 0, changes: edit)
        let a = plan.members[0].id
        let b = Bill(amount: 2350, currency: "CNY", payer: a, category: "餐饮", shares: [a: 2350])
        try phone.record(phone.state(plan), bill: b, day: day, station: row.id)
        let s = try phone.state(plan)
        let item = s.itinerary(day)[0]
        XCTAssertEqual(s.impact(item).label, "1 条备注 · 1 笔消费")
        try phone.removeStop(s, item)
        let dropped = try phone.state(plan)
        XCTAssertEqual(dropped.itinerary(day).count, 2)
        XCTAssertEqual(dropped.notes.first?.note?.text, edit.note)
        XCTAssertEqual(dropped.totals["CNY"]?.net, 2350)
        XCTAssertEqual(dropped.stop(item.id)?.title, item.title)
        try phone.record(dropped, bill: b, day: day, station: item.id)
        XCTAssertThrowsError(try phone.removeStop(dropped, item))
    }

    func testDeleteRecordsIsScopedAndAtomicAcrossDevices() throws {
        let day = plan.days[0].id
        let row = try phone.state(plan).itinerary(day)[0]
        try phone.add(phone.state(plan), day: day, title: row.title)
        let other = try phone.state(plan).itinerary(day).last!
        let a = plan.members[0].id
        for id in [row.id, row.id, other.id, nil] {
            let b = Bill(amount: 500, currency: "CNY", payer: a, category: "餐饮", shares: [a: 500])
            try phone.record(phone.state(plan), bill: b, day: day, station: id)
        }
        let photo = Photo(digest: String(repeating: "a", count: 64), size: 100, ext: "png")
        try phone.writeNote(
            phone.state(plan), note: JournalNote(text: "公园", photos: [photo]), day: day, station: row.id)
        try phone.writeNote(phone.state(plan), note: JournalNote(photos: [photo]), day: day, station: other.id)
        let s = try phone.state(plan)
        XCTAssertEqual(s.impact(row).label, "1 张照片 · 1 条备注 · 2 笔消费")
        try phone.removeStop(s, row, keepRecords: false)
        let edited = try phone.state(plan)
        XCTAssertThrowsError(try mac.merge(Array(edited.events.dropLast()), plan: plan))
        XCTAssertEqual(try mac.state(plan).events.count, 0)
        try mac.merge(edited.events, plan: plan)
        let final = try mac.state(plan)
        XCTAssertEqual(final.totals["CNY"]?.net, 1000)
        XCTAssertEqual(final.itinerary(day).last, other)
        XCTAssertEqual(final.notes.map(\.station), [other.id])
        XCTAssertEqual(final.photos, [photo])
        let restored = try mac.recover(TravelFile.wrap(JourneyBackup(final)))
        let copy = try mac.state(mac.plan(restored))
        XCTAssertEqual(copy.itinerary(copy.plan.days[0].id).count, 3)
        XCTAssertEqual(copy.bills.count, 2)
        try Store.validateStream(copy.events, plan: copy.plan)
    }

    func testRevealHistoryThenMapOrFlickDirectly() {
        func snap(_ start: Double, _ offset: Double, _ velocity: Double, _ history: Double = 88) -> Double {
            DayPose.target(
                start: start, offset: offset, velocity: velocity, history: history, map: 420, proposed: offset + 50)
        }
        XCTAssertEqual(snap(0, -42, -0.2), -88)
        XCTAssertEqual(snap(-88, -125, -0.5), -420)
        XCTAssertEqual(snap(0, -64, -1.5), -420)
        XCTAssertEqual(snap(-420, -380, 0.5), 0)
        XCTAssertEqual(snap(0, -48, -0.4, 0), -420)
        XCTAssertEqual(snap(130, 45, -1.6), 95)
        XCTAssertEqual(snap(0, 46, 0.8), 96)
        XCTAssertEqual(snap(0, -6, 0), 0)
    }

    func testInterruptedStopDeletionSpanningTwoSegments() async throws {
        let cloud = MemoryBox()
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: cloud)
        let day = plan.days[0].id
        let item = try XCTUnwrap(phone.state(plan).itinerary(day).first)
        let device = try phone.deviceID
        let edits = (1...127).map { i in
            let note = JournalNote(text: "记录 \(i)")
            return FieldEvent(
                id: UUID().uuidString, device: device, trip: plan.id, generation: plan.generation, seq: i,
                key: "note/" + note.id, parents: [], day: day, station: item.id, base: nil, time: Date(),
                value: .note(note))
        }
        try phone.merge(edits, plan: plan)
        try phone.removeStop(phone.state(plan), item, keepRecords: false)
        await cloud.interrupt()
        do {
            _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: cloud)
            XCTFail("第一段写入后中断应报告失败")
        } catch {}
        do {
            _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: cloud)
            XCTFail("不应导入只有第一段的删除操作")
        } catch {}
        XCTAssertEqual(try mac.state(plan).events.count, 0)
        _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: cloud)
        let final = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: cloud)
        XCTAssertEqual(final.events.count, 255)
        XCTAssertEqual(final.itinerary(day).count, 2)
        XCTAssertTrue(final.notes.isEmpty)
        XCTAssertTrue(final.conflicts.isEmpty)
    }

    func testSidebarSortIsIndependentOfDownloadOrderAndCurrentTrip() throws {
        func sample(_ name: String, _ from: String, _ to: String, days: Int = 1) throws -> PublishedPlan {
            let id = try mac.saveTrip(
                name: name, start: from, end: to, cities: [Destination("南京", days: days)], members: ["我"])
            return try mac.plan(id)
        }
        let old = try sample("去年", "2025-12-30", "2025-12-30")
        let newest = try sample("最近", "2027-01-01", "2027-01-01")
        let same = try sample("跨年", "2027-01-01", "2027-01-02", days: 2)
        let undated = try sample("未定", "", "")
        for plans in [[old, newest, undated, same], [undated, same, newest, old]] {
            XCTAssertEqual(
                plans.sorted(by: PublishedPlan.newestFirst).map(\.id), [same.id, newest.id, old.id, undated.id])
        }
    }

    func testJournalDaysRespectScopeAndOriginalTime() throws {
        let d = plan.days[0]
        let row = try phone.state(plan).itinerary(d.id)[0]
        try phone.mark(phone.state(plan), row, .done)
        try phone.writeNote(phone.state(plan), note: JournalNote(text: "这一站"), day: d.id, station: row.id)
        let member = plan.members[0].id
        try phone.record(
            phone.state(plan),
            bill: Bill(amount: 660, currency: "CNY", payer: member, category: "餐饮", shares: [member: 660]), day: d.id,
            station: row.id)
        var state = try phone.state(plan)
        let zoneDate = ISO8601DateFormatter().date(from: "2024-02-28T16:30:00Z")!
        let note = JournalNote(text: "全程")
        func event(_ trip: String, _ time: Date, _ seq: Int, parents: [String] = []) -> FieldEvent {
            FieldEvent(
                id: freshID(), device: plan.writer, trip: trip, generation: trip, seq: seq, key: "note/" + note.id,
                parents: parents, day: nil, station: nil, base: nil, time: time, value: .note(note))
        }
        let first = event(plan.id, zoneDate, 1)
        state = TravelState(
            plan: plan,
            events: state.events + [
                first, event(plan.id, zoneDate.addingTimeInterval(86400), 2, parents: [first.id]),
                event(freshID(), zoneDate.addingTimeInterval(-86400), 1),
            ])
        XCTAssertTrue(state.events.allSatisfy { $0.trip == plan.id && $0.generation == plan.generation })
        XCTAssertFalse(state.conflicts.contains(first.key))
        let index = JourneyCalendar(state)
        XCTAssertEqual(index.days[d.date]?.totals["CNY"], 660)
        XCTAssertEqual(index.days[d.date]?.events.count, 3)
        XCTAssertEqual(index.days["2024-02-29"]?.events.count, 1)
        XCTAssertNil(index.days["2024-03-01"])
        XCTAssertNil(index.days["2024-02-28"])
        XCTAssertEqual(JourneyCalendar.cells("2024-02").last, "2024-02-29")
        XCTAssertEqual(JourneyCalendar.cells("2024-02").prefix(3), ["", "", ""])
        XCTAssertTrue(JourneyCalendar.cells("bad").isEmpty)
    }

    func testThreeEntryViewsAndSnapping() {
        func target(_ start: Double, _ delta: Double, _ velocity: Double = 0.3, _ history: Double = 78) -> Double {
            DayPose.target(
                start: start, offset: start + delta, velocity: velocity, history: history, map: 420,
                proposed: start + delta, middle: 190)
        }
        XCTAssertEqual(DayPose.startup(nil, legacyMap: nil), .map)
        XCTAssertEqual(DayPose.startup(nil, legacyMap: false), .focus)
        XCTAssertEqual(DayPose.startup("overview", legacyMap: false), .overview)
        XCTAssertEqual(DayPose.startup("history", legacyMap: true), .map)
        XCTAssertEqual(target(-420, 70), -190)
        XCTAssertEqual(target(-190, 62), 0)
        XCTAssertEqual(target(0, -62, -0.35), -78)
        XCTAssertEqual(target(-78, -48, -0.35), -190)
        XCTAssertEqual(target(0, -68, -0.35, 0), -190)
        XCTAssertEqual(target(-190, -90, -0.35), -420)
        XCTAssertEqual(target(-420, 120, 1.6), 0)
        XCTAssertEqual(target(0, -68, -1.45), -420)
        XCTAssertEqual(target(-190, -6, 0), -190)
        XCTAssertEqual(target(60, 60), 120)
    }
}
