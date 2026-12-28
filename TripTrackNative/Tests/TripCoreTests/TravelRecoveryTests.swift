import XCTest

@testable import TripCore

extension JourneyTests {
    func testOfflineSheetHasConfirmedOvernightTimesBeforeQuickAdd() throws {
        let ride = try reservation("train", "2027-04-06T23:10:00+09:00", "2027-04-07T00:50:00+09:00", schedule: false)
        let batch = try mac.submitPlan(trip: plan.id, title: "跨夜列车", request: "check-sheet", items: [ride])
        let items = try mac.items(batch.id)
        let trial = try mac.preview(items.map { Decision($0.id) }, items: items)
        let before = try TravelSheet.render(store: mac, trip: plan.trip)
        XCTAssertFalse(before.contains("23:10"))
        try mac.adopt(trial)
        let page = try TravelSheet.render(store: mac, trip: plan.trip)
        XCTAssertTrue(page.contains("23:10"))
        XCTAssertTrue(page.contains("00:50"))
        XCTAssertTrue(page.contains("京都站"))
        XCTAssertTrue(page.contains("奈良站"))
        XCTAssertFalse(page.contains("train 01"))
        XCTAssertEqual(try mac.plan(plan.id).stops.count, plan.stops.count)
    }

    func testDamagedArchiveOnlyReplacedWithVerifiedRemoteOriginal() async throws {
        let cloud = MemoryBox()
        let source = try photo(7)
        let asset = try Photo.inspect(source)
        let original = try Data(contentsOf: source)
        try mac.writeNote(mac.state(plan), note: JournalNote(photos: [asset]), day: nil, station: nil)
        try await cloud.put(asset.key, data: original)
        let state = try mac.state(plan)
        _ = try await mac.archiveOriginals(state, from: cloud)
        let dest = try mac.archiveFile(asset)
        let broken = try Data(contentsOf: photo(8))
        try broken.write(to: dest)
        try await cloud.put(asset.key, data: Data("bad".utf8))
        do {
            _ = try await mac.archiveOriginals(state, from: cloud)
            XCTFail("没有完整来源不能确认归档")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: dest), broken)
        try await cloud.put(asset.key, data: original)
        let recovered = try await mac.archiveOriginals(state, from: cloud)
        XCTAssertEqual(recovered, [asset.key])
        XCTAssertEqual(try Data(contentsOf: dest), original)
        let backups = try FileManager.default.contentsOfDirectory(
            at: dest.deletingLastPathComponent(), includingPropertiesForKeys: nil
        )
        .filter { $0.lastPathComponent.hasSuffix(".damaged") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(backups.first)), broken)
        _ = try await mac.archiveOriginals(state, from: cloud)
        XCTAssertEqual(try Data(contentsOf: dest), original)
    }

    func testUnreferencedStagingRespectsOtherTripsAndSharedPhotos() throws {
        let source = try photo(18)
        let asset = try Photo.inspect(source)
        try phone.hold(source, photo: asset)
        XCTAssertEqual(try phone.unlinkedPhotos().bytes, Int64(asset.size))
        let note = JournalNote(photos: [asset])
        try phone.writeNote(phone.state(plan), note: note, day: nil, station: nil)
        let newTrip = try mac.saveTrip(
            name: "同日对照", start: "2027-04-05", end: "2027-04-05",
            cities: [Destination("南京", days: 1)], members: ["我"])
        let other = try mac.plan(newTrip)
        XCTAssertNotEqual(other.id, plan.id)
        try phone.install(other)
        let shared = JournalNote(photos: [asset])
        try phone.writeNote(phone.state(other), note: shared, day: nil, station: nil)
        try phone.save(phone.state(plan), key: "note/" + note.id, value: .removed)
        XCTAssertEqual(try phone.unlinkedPhotos().count, 0)
        try phone.save(phone.state(other), key: "note/" + shared.id, value: .removed)
        let found = try phone.unlinkedPhotos()
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.bytes, Int64(asset.size))
        XCTAssertEqual(try Photo.inspect(phone.outbox(asset)), asset)
    }

    func testTripSyncFailureClearsOnlyForItsOwnGeneration() throws {
        let newTrip = try mac.saveTrip(
            name: "同日对照", start: "2027-04-05", end: "2027-04-05",
            cities: [Destination("南京", days: 1)], members: ["我"])
        let other = try mac.plan(newTrip)
        XCTAssertNotEqual(other.id, plan.id)
        try phone.install(other)
        try phone.setSyncFailed(true, for: plan)
        try phone.setSyncFailed(false, for: other)
        phone = nil
        phone = try Store(home: root.appendingPathComponent("Phone"))
        XCTAssertTrue(try phone.syncFailed(for: plan))
        XCTAssertFalse(try phone.syncFailed(for: other))
        try phone.setSyncFailed(false, for: plan)
        XCTAssertFalse(try phone.syncFailed(for: plan))
    }

    func testStaleReceiptCannotDiscardLastGoodOriginal() async throws {
        let box = MemoryBox()
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        let source = try photo(12)
        let asset = try Photo.inspect(source)
        let bytes = try Data(contentsOf: source)
        try phone.hold(source, photo: asset)
        try phone.writeNote(phone.state(plan), note: JournalNote(photos: [asset]), day: nil, station: nil)
        _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        let junk = Data(repeating: 1, count: asset.size)
        try junk.write(to: mac.archiveFile(asset))
        try await box.put(asset.key, data: junk)
        do {
            _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
            XCTFail("坏副本不能再次获确认")
        } catch {}
        do {
            _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
            XCTFail("旧回执不能证明当前云端副本完整")
        } catch {}
        phone = nil
        phone = try Store(home: root.appendingPathComponent("Phone"))
        XCTAssertEqual(try Data(contentsOf: phone.outbox(asset)), bytes)
        XCTAssertEqual(try phone.retained(phone.state(plan)), [asset])
        try await box.put(asset.key, data: bytes)
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
        XCTAssertTrue(try phone.retained(phone.state(plan)).isEmpty)
        XCTAssertEqual(try Data(contentsOf: phone.localOriginal(asset)), bytes)
        XCTAssertEqual(try Data(contentsOf: mac.localOriginal(asset)), bytes)
    }
}
