import XCTest

@testable import TripCore

extension JourneyTests {
    private func makePortable() throws -> (URL, PublishedPlan, Photo, Data) {
        let ride = try reservation("train", "2027-04-06T23:10:00+09:00", "2027-04-07T00:50:00+09:00", schedule: true)
        let batch = try mac.submitPlan(trip: plan.id, title: "跨夜列车", request: "pack-ride", items: [ride])
        let items = try mac.items(batch.id)
        try mac.adopt(mac.preview(items.map { Decision($0.id) }, items: items))
        let p = try mac.plan(plan.id)
        let order = try XCTUnwrap(p.reservations?.first)
        let pdf = root.appendingPathComponent("ticket.pdf")
        let bytes = Data("%PDF-1.4\nJ1 train\n%%EOF\n".utf8)
        try bytes.write(to: pdf)
        let ticket = try mac.importMaterial(pdf)
        try mac.saveMeta("files/" + order.id, [ticket.lastPathComponent])
        let file = try photo(31)
        let asset = try Photo.inspect(file)
        try mac.hold(file, photo: asset)
        try mac.writeNote(mac.state(p), note: JournalNote(text: "合成", photos: [asset]), day: nil, station: nil)
        let payer = p.members[0].id
        for (amount, kind) in [(2501, Bill.Kind.cost), (300, .refund)] {
            let bill = Bill(
                amount: amount, currency: "CNY", payer: payer, category: "餐饮", kind: kind, shares: [payer: amount])
            try mac.record(mac.state(p), bill: bill, day: nil, station: nil)
        }
        let pack = try mac.exportPackage(p, into: root)
        return (pack, p, asset, bytes)
    }

    func testPackageOfflineRoundTripKeepsAttachmentsAfterRekey() throws {
        let (pack, old, asset, bytes) = try makePortable()
        let preview = try TravelPackage.inspect(pack)
        XCTAssertTrue(preview.problems.isEmpty)
        XCTAssertFalse(preview.legacy)
        XCTAssertEqual(preview.photoCount, 1)
        XCTAssertEqual(preview.pendingCount, 1)
        XCTAssertEqual(preview.attachmentCount, 1)
        let fresh = try Store(home: root.appendingPathComponent("Empty"))
        XCTAssertTrue(try fresh.trips().isEmpty)
        let id = try fresh.restorePackage(preview)
        let reopened = try Store(home: fresh.directory)
        let p = try reopened.plan(id)
        let state = try reopened.state(p)
        XCTAssertNotEqual(old.id, id)
        let order = try XCTUnwrap(p.reservations?.first)
        XCTAssertNotEqual(order.id, old.reservations?.first?.id)
        XCTAssertEqual(order.times, ["23:10", "00:50"])
        XCTAssertEqual(p.days.map(\.timezone), old.days.map(\.timezone))
        XCTAssertEqual(state.totals["CNY"]?.net, 2201)
        XCTAssertEqual(reopened.waiting(state), [asset])
        XCTAssertEqual(try Photo.inspect(reopened.localOriginal(asset)), asset)
        let names = try XCTUnwrap(reopened.meta("files/" + order.id, [String].self))
        XCTAssertEqual(names.count, 1)
        let doc = try XCTUnwrap(reopened.inboxFiles().first { names.contains($0.lastPathComponent) })
        XCTAssertEqual(try Data(contentsOf: doc), bytes)
        XCTAssertEqual(try mac.trips().count, 1)
    }

    func testPackageRejectsDamageAfterPreviewAndNeverFollowsSymlinks() throws {
        let (pack, _, asset, _) = try makePortable()
        let preview = try TravelPackage.inspect(pack)
        let path = pack.appendingPathComponent(asset.key)
        let original = try Data(contentsOf: path)
        let fresh = try Store(home: root.appendingPathComponent("Protected"))
        try FileManager.default.removeItem(at: path)
        XCTAssertFalse(try TravelPackage.inspect(pack).problems.isEmpty)
        XCTAssertThrowsError(try fresh.restorePackage(preview))
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: mac.localOriginal(asset))
        XCTAssertThrowsError(try fresh.restorePackage(preview))
        try FileManager.default.removeItem(at: path)
        try original.write(to: path)
        let pdf = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: pack, includingPropertiesForKeys: nil).first {
                $0.pathExtension == "pdf"
            })
        try Data("corrupt".utf8).write(to: pdf)
        XCTAssertTrue(try TravelPackage.inspect(pack).problems.contains { $0.contains("附件") })
        XCTAssertThrowsError(try fresh.restorePackage(preview))
        XCTAssertTrue(try fresh.trips().isEmpty)
        XCTAssertTrue(try fresh.inboxFiles().isEmpty)
        try Data("changed".utf8).write(to: pack.appendingPathComponent("manifest.json"))
        XCTAssertThrowsError(try TravelPackage.inspect(pack))
    }

    func testLegacyStructureShowsLimitsAndCanStillRecover() throws {
        let (_, p, _, _) = try makePortable()
        let file = root.appendingPathComponent("old.json")
        try TravelFile.wrap(JourneyBackup(mac.state(p))).write(to: file)
        let old = try TravelPackage.inspect(file)
        XCTAssertTrue(old.legacy)
        XCTAssertEqual(old.photoCount, 1)
        let dest = try Store(home: root.appendingPathComponent("New"))
        let id = try dest.restorePackage(old)
        XCTAssertNotEqual(p.id, id)
        XCTAssertEqual(try dest.state(dest.plan(id)).totals["CNY"]?.net, 2201)
        XCTAssertTrue(try dest.inboxFiles().isEmpty)
    }
}
