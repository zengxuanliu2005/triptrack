import Foundation
import XCTest

@testable import TripCore

actor MemoryBox: ArchiveTransport {
    var files = [String: Data]()
    var failOnce = false
    func interrupt() { failOnce = true }
    func list() async throws -> [String] { Array(files.keys) }
    func put(_ key: String, data: Data) async throws {
        XCTAssertTrue(NJUCloud.valid(key))
        files[key] = data
        if failOnce {
            failOnce = false
            throw TripError("中断")
        }
    }
    func fetch(_ key: String) async throws -> Data {
        guard let d = files[key] else { throw TripError("不存在") }
        return d
    }
    func discard(_ key: String) { files[key] = nil }
}
extension JourneyTests {
    func testSevenDaysAndReplays() async throws {
        let box = MemoryBox()
        _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        let cloudPlans = try await JourneySync.discover(box)
        XCTAssertEqual(cloudPlans.first?.id, plan.id)
        let snapshot = plan!
        var events = [FieldEvent]()
        let device = try phone.deviceID
        for i in 0..<500 {
            let day = plan.days[i % 7].id
            let s = FieldStop(day: day, title: "临时站\(i)", rank: Rank.balanced(i))
            events.append(
                FieldEvent(
                    id: UUID().uuidString, device: device, trip: plan.id, generation: plan.generation, seq: i + 1,
                    key: "add/" + s.id, parents: [], day: day, station: s.id, base: nil, time: Date(),
                    value: .addition(s)))
        }
        XCTAssertEqual(try phone.merge(events, plan: snapshot), 500)
        mac = nil
        _ = try await JourneySync.run(store: phone, plan: snapshot, desktop: false, cloud: box)
        let files = try await box.list()
        let segments = files.filter { $0.hasSuffix(".jsonl") }.sorted()
        XCTAssertEqual(segments.count, 4)
        let missing = segments[1]
        let bytes = try await box.fetch(missing)
        await box.discard(missing)
        mac = try Store(home: root.appendingPathComponent("Mac"))
        do {
            _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
            XCTFail("gap")
        } catch {}
        XCTAssertEqual(try mac.state(plan).events.count, 0)
        try await box.put(missing, data: Data("bad".utf8))
        do {
            _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
            XCTFail("corruption")
        } catch {}
        XCTAssertEqual(try mac.state(plan).events.count, 0)
        try await box.put(missing, data: bytes)
        let merged = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: box)
        XCTAssertEqual(merged.events.count, 500)
        XCTAssertTrue(merged.conflicts.isEmpty)
        let confirmed = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: box)
        XCTAssertEqual(confirmed.events.count, 500)
        XCTAssertEqual(try phone.meta("report/" + plan.id, SyncReport.self)?.accepted, 500)
        for _ in 0..<100 { XCTAssertEqual(try mac.merge([events[3]], plan: plan), 0) }
    }
    func testConcurrentChangesAndRecovery() async throws {
        let cloud = MemoryBox()
        let stop = try XCTUnwrap(TravelState(plan: plan).itinerary(plan.days[0].id).first)
        for _ in 0..<20 {
            try mac.mark(mac.state(plan), stop, .skipped)
            try phone.mark(phone.state(plan), stop, .done)
            let a = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: cloud)
            XCTAssertEqual(a.conflicts.count, 0)
            await cloud.interrupt()
            do {
                _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: cloud)
                XCTFail("interruption")
            } catch {}
            _ = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: cloud)
            let c = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: cloud)
            let key = try XCTUnwrap(c.conflicts.first)
            XCTAssertEqual(c.heads[key]?.count, 2)
            XCTAssertThrowsError(try phone.resolve(c, key: key, keeping: nil))
            try mac.resolve(c, key: key, keeping: c.heads[key]!.first!.id)
            _ = try await JourneySync.run(store: mac, plan: plan, desktop: true, cloud: cloud)
            let synced = try await JourneySync.run(store: phone, plan: plan, desktop: false, cloud: cloud)
            XCTAssertEqual(synced.conflicts, [])
        }
        let backup = try TravelFile.wrap(JourneyBackup(mac.state(plan)))
        var restored = Set<String>()
        for _ in 0..<10 {
            let id = try mac.recover(backup)
            let p = try mac.plan(id)
            XCTAssertNotEqual(p.generation, plan.generation)
            XCTAssertEqual(try mac.state(p).events.count, 60)
            XCTAssertEqual(p.stops.count, 3)
            restored.insert(id)
        }
        XCTAssertEqual(restored.count, 10)
        XCTAssertThrowsError(try mac.recover(backup.dropLast()))
    }
    func testDeletionWithOfflineVisitConflicts() throws {
        let state = try phone.state(plan)
        let s = state.itinerary(plan.days[0].id)[0]
        try phone.mark(state, s, .done)
        try mac.remove(plan.stops[0])
        let next = try mac.plan(plan.id)
        try mac.merge(phone.state(plan).events, plan: next)
        let merged = try mac.state(next)
        XCTAssertEqual(merged.conflicts, ["visit/" + s.id])
        XCTAssertEqual(merged.visit(s.id)?.original.title, s.title)
    }
}
