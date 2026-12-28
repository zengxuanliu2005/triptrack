import Foundation
import ImageIO
import XCTest

@testable import TripCore

private struct SimulatedReceipt: Codable {
    let generation: String
    let seen: [String: Int]
    var archivedPhotos: [String]?
}

extension JourneyTests {
    func testColdRestoreReconcilesTicketsRefundsAndSeparatelyExportedOriginals() async throws {
        let cloud = MemoryBox()
        let ticket = try reservation("train", "2027-04-06T23:10:00+09:00", "2027-04-07T00:50:00+09:00", schedule: true)
        let batch = try mac.submitPlan(trip: plan.id, title: "跨夜验收", request: "recovery-ticket", items: [ticket])
        let items = try mac.items(batch.id)
        try mac.adopt(mac.preview(items.map { Decision($0.id) }, items: items))
        let current = try mac.plan(plan.id)
        _ = try await JourneySync.run(store: mac, plan: current, desktop: true, cloud: cloud)
        let start = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: cloud)
        let day = current.days[2].id
        let arrival = try XCTUnwrap(start.itinerary(day).first)
        let image = try photo(16)
        let asset = try Photo.inspect(image)
        try phone.hold(image, photo: asset)
        try phone.writeNote(start, note: JournalNote(text: "午夜到站", photos: [asset]), day: day, station: arrival.id)
        let a = current.members[0].id
        let b = current.members[1].id
        for kind in [Bill.Kind.cost, .refund] {
            let amount = kind == .cost ? 2501 : 300
            let shares = try Bill.split(amount, weights: [(a, 1), (b, 1)])
            let bill = Bill(amount: amount, currency: "CNY", payer: a, category: "交通", kind: kind, shares: shares)
            try phone.record(phone.state(current), bill: bill, day: day, station: arrival.id)
        }
        await cloud.interrupt()
        do {
            _ = try await JourneySync.run(store: phone, plan: current, desktop: false, cloud: cloud)
            XCTFail("upload interruption not surfaced")
        } catch {}
        phone = try Store(home: root.appendingPathComponent("Phone"))
        XCTAssertEqual(try phone.waiting(phone.state(current)).count, 1)
        _ = try await JourneySync.run(store: phone, plan: current, desktop: false, cloud: cloud)
        let state = try await JourneySync.run(store: mac, plan: current, desktop: true, cloud: cloud)
        _ = try await JourneySync.run(store: phone, plan: current, desktop: false, cloud: cloud)
        XCTAssertTrue(try phone.retained(phone.state(current)).isEmpty)
        let backup = try TravelFile.wrap(JourneyBackup(state))
        let separate = root.appendingPathComponent(asset.key)
        try FileManager.default.copyItem(at: mac.localOriginal(asset), to: separate)
        let coldHome = root.appendingPathComponent("Coldrecovery")
        let fresh = try Store(home: coldHome)
        let id = try fresh.recover(backup)
        let restored = try fresh.state(fresh.plan(id))
        let row = try XCTUnwrap(restored.itinerary(restored.plan.days[2].id).first)
        XCTAssertEqual(restored.reservations.count, 1)
        XCTAssertEqual(row.fixed, 50)
        XCTAssertEqual(restored.notes.count, 1)
        XCTAssertEqual(restored.notes.first?.station, row.id)
        XCTAssertEqual(restored.photos, [asset])
        XCTAssertFalse(FileManager.default.fileExists(atPath: try fresh.localOriginal(asset).path))
        try fresh.hold(separate, photo: asset)
        let reopened = try Store(home: coldHome)
        XCTAssertEqual(try Photo.inspect(reopened.localOriginal(asset)), asset)
        let result = try reopened.state(reopened.plan(id))
        XCTAssertEqual(result.bills.count, 2)
        XCTAssertEqual(result.totals["CNY"]?.net, 2201)
        XCTAssertEqual(result.totals["CNY"]?.payments.first?.amount, state.totals["CNY"]?.payments.first?.amount)
        XCTAssertTrue(result.bills.allSatisfy { $0.station == row.id })
        XCTAssertTrue(result.conflicts.isEmpty)
    }

    func testMediaRequiresMatchingArchiveAndLogReceiptAcrossRestarts() async throws {
        let box = MemoryBox()
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        let source = try photo(5)
        let prepared = try await phone.preparePhoto(source, excluding: [])
        let asset = try XCTUnwrap(prepared)
        let file = try phone.outbox(asset)
        let saved = JournalNote(text: "离线原件", photos: [asset])
        try phone.writeNote(phone.state(plan), note: saved, day: plan.days[1].id, station: nil)
        _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
        phone = try Store(home: root.appendingPathComponent("Phone"))
        let me = try phone.deviceID
        let key = "tt1_ack_" + plan.generation + "_" + plan.writer + ".json"
        var receipt = SimulatedReceipt(generation: plan.generation, seen: [me: 1])
        for record in [
            receipt,
            SimulatedReceipt(generation: plan.generation, seen: [me: 0], archivedPhotos: [asset.key]),
            SimulatedReceipt(generation: plan.generation, seen: [me: 1], archivedPhotos: ["unrelated"]),
        ] {
            try await box.put(key, data: TravelFile.wrap(record))
            _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
            XCTAssertEqual(try Photo.inspect(file), asset)
        }
        receipt.archivedPhotos = [asset.key]
        var broken = try TravelFile.wrap(receipt)
        broken.removeLast()
        try await box.put(key, data: broken)
        do {
            _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
            XCTFail("a corrupt receipt must fail before cleanup")
        } catch {}
        XCTAssertEqual(try Photo.inspect(file), asset)
        await box.discard(key)
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        let original = try mac.archiveFile(asset)
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))
        XCTAssertEqual(try Photo.inspect(file), asset)
        // A failed final ACK write is not a successful sync, even after the Mac has the original.
        await box.interrupt()
        do {
            _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
            XCTFail("interrupted ACK should fail")
        } catch {}
        XCTAssertEqual(try Photo.inspect(file), asset)
        _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        mac = try Store(home: root.appendingPathComponent("Mac"))
        XCTAssertEqual(try Photo.inspect(mac.localOriginal(asset)), asset)
        XCTAssertEqual(try mac.state(plan).notes.count, 1)
        XCTAssertEqual(try Photo.inspect(source), asset)
    }

    func testCorruptRemotePhotoNeverAuthorizesCleanup() async throws {
        let box = MemoryBox()
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        let source = try photo(6)
        let asset = try Photo.inspect(source)
        try phone.hold(source, photo: asset)
        try phone.writeNote(phone.state(plan), note: JournalNote(photos: [asset]), day: nil, station: nil)
        _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
        let ack = "tt1_ack_" + plan.generation + "_" + plan.writer + ".json"
        let before = try await box.fetch(ack)
        try await box.put(asset.key, data: Data(repeating: 1, count: asset.size))
        do {
            _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
            XCTFail("same-size corruption must fail")
        } catch {}
        let after = try await box.fetch(ack)
        XCTAssertEqual(before, after)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try mac.archiveFile(asset).path))
        await box.discard(asset.key)
        _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
        let repaired = try await box.fetch(asset.key)
        try asset.check(repaired)
        XCTAssertEqual(try Photo.inspect(phone.outbox(asset)), asset)
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        XCTAssertEqual(try Photo.inspect(mac.archiveFile(asset)), asset)
    }

    func testStagingRejectsCorruptExistingFileAndSymlink() throws {
        let real = try photo(10)
        let asset = try Photo.inspect(real)
        try phone.hold(real, photo: asset)
        let file = try phone.outbox(asset)
        try Data("bad".utf8).write(to: file)
        XCTAssertThrowsError(try phone.hold(real, photo: asset))
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: real)
        XCTAssertThrowsError(try phone.hold(real, photo: asset))
        XCTAssertEqual(try Photo.inspect(real), asset)
    }

    func testUploadAloneCannotDiscardTheOnlyStagedCopy() async throws {
        let box = MemoryBox()
        let source = try photo(2)
        let asset = try Photo.inspect(source)
        try phone.hold(source, photo: asset)
        try phone.writeNote(
            phone.state(plan), note: JournalNote(photos: [asset]), day: plan.days[0].id, station: nil)
        let local = try phone.outbox(asset)
        try await phone.flush(phone.state(plan), to: box)
        XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))
        XCTAssertEqual(try Photo.inspect(local), asset)
        XCTAssertTrue(try phone.waiting(phone.state(plan)).isEmpty)
    }

    func photo(_ n: Int) throws -> URL {
        let u = root.appendingPathComponent("sample-\(n).png")
        let c = try XCTUnwrap(
            CGContext(
                data: nil, width: 28, height: 28, bitsPerComponent: 8, bytesPerRow: 112,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(red: CGFloat(n) / 110, green: 0.6, blue: 0.2, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 28, height: 28))
        let dst = try XCTUnwrap(CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dst, try XCTUnwrap(c.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dst))
        return u
    }
    func testBatchOfHundredPreservesSourcesAndOfflineQueue() async throws {
        let cloud = MemoryBox()
        var photos = [Photo]()
        for n in 0..<100 {
            let url = try photo(n)
            let p = try Photo.inspect(url)
            try phone.hold(url, photo: p)
            try p.cache(url, in: root)
            XCTAssertTrue(FileManager.default.fileExists(atPath: p.thumb(in: root).path))
            photos.append(p)
        }
        XCTAssertEqual(Set(photos.map(\.key)).count, 100)
        let note = JournalNote(text: "步行", rating: 4, photos: photos)
        try phone.writeNote(phone.state(plan), note: note, day: plan.days[0].id, station: plan.stops[0].id)
        let state = try phone.state(plan)
        XCTAssertEqual(phone.waiting(state).count, 100)
        await cloud.interrupt()
        do {
            try await phone.flush(state, to: cloud)
            XCTFail("expected network error")
        } catch {}
        XCTAssertEqual(phone.waiting(state).count, 100)
        try await phone.flush(state, to: cloud)
        XCTAssertEqual(phone.waiting(state).count, 0)
        let files = try await cloud.list()
        XCTAssertEqual(files.count, 100)
        for i in photos.indices {
            let data = try await photos[i].fetch(cloud)
            XCTAssertEqual(data, try Data(contentsOf: root.appendingPathComponent("sample-\(i).png")))
        }
        let backup = try TravelFile.wrap(JourneyBackup(state))
        let id = try mac.recover(backup)
        XCTAssertEqual(try mac.state(mac.plan(id)).photos.count, 100)
    }
    func testPhotoAndRatingValidation() throws {
        let p = try Photo.inspect(photo(4))
        XCTAssertThrowsError(try p.check(Data("invalid".utf8)))
        XCTAssertThrowsError(try JournalNote(text: "X", rating: 6).validate())
        XCTAssertThrowsError(try JournalNote(photos: [p, p]).validate())
        XCTAssertThrowsError(try JournalNote().validate())
    }
}
