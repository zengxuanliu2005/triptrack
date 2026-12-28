import GRDB
import XCTest

@testable import TripCore

extension CoreTests {
    func testSevenDaysFromElevenPublicGuides() throws {
        let trip = try store.saveTrip(
            name: "关西", start: "2027-04-05", end: "2027-04-11",
            cities: [
                Destination("京都", days: 3, timezone: "Asia/Tokyo"), Destination("奈良", days: 1, timezone: "Asia/Tokyo"),
                Destination("大阪", days: 3, timezone: "Asia/Tokyo"),
            ], members: ["我"])
        let dates = try store.days(trip)
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/kansai.json")
        let notes = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        let proposals = try notes.map { row -> Proposal in
            var json = row
            let day = try XCTUnwrap(json.removeValue(forKey: "day") as? Int)
            json["dayId"] = dates[day - 1].id
            return try Proposal.decode(JSONSerialization.data(withJSONObject: json))
        }
        XCTAssertEqual(Set(proposals.compactMap(\.url)).count, 11)
        let cli = try Store(home: dir, agent: true)
        let b = try cli.createBatch(trip: trip, source: "关西七日")
        let ids = try cli.propose(batch: b, proposals: proposals)
        try cli.submit(batch: b, request: "kansai")
        let review = try store.pending(trip)
        XCTAssertTrue(try store.places(trip).isEmpty)
        XCTAssertEqual(review.count, 11)
        try store.decide(ids.map { Decision($0) }, preview: review)
        let result = try Store(home: dir, agent: true)
        let saved = try result.places(trip)
        XCTAssertEqual(saved.count, 11)
        XCTAssertTrue(saved.allSatisfy { $0.point == nil })
        let dictionary = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
        for d in dates {
            let plan = try result.stops(day: d.id)
            XCTAssertFalse(plan.isEmpty)
            XCTAssertEqual(
                plan.map { dictionary[$0.placeId]!.name }, proposals.filter { $0.dayId == d.id }.compactMap(\.name))
            XCTAssertTrue(plan.allSatisfy { dictionary[$0.placeId]?.city == d.city })
        }
        XCTAssertTrue(try result.pending(trip).isEmpty)
    }

    func testShiftDatesAndRollbackShortening() throws {
        try store.insert(trip: trip, day: days[2].id, place: places[1])
        let original = days.map(\.id)
        _ = try store.saveTrip(
            id: trip, name: "换日期", start: "2028-02-29", end: "2028-03-02", cities: [Destination("南京", days: 3)],
            members: ["我", "阿宁"])
        XCTAssertEqual(try store.days(trip).map(\.id), original)
        _ = try store.saveTrip(
            id: trip, name: "换日期", start: "2028-02-27", end: "2028-02-29", cities: [Destination("南京", days: 3)],
            members: ["我", "阿宁"])
        XCTAssertEqual(try store.days(trip).map(\.id), original)
        let changes = try count("change_log")
        XCTAssertThrowsError(
            try store.saveTrip(
                id: trip, name: "截断", start: "2028-02-27", end: "2028-02-28", cities: [Destination("上海", days: 2)],
                members: ["我"]))
        XCTAssertEqual(try count("change_log"), changes)
        XCTAssertEqual(try store.trips().first?.name, "换日期")
        XCTAssertEqual(try store.members(trip).count, 2)
    }
    func testOrderCollisionRecoveryAndStaleLeg() throws {
        let d = days[0].id
        let ids = try places.map { try store.insert(trip: trip, day: d, place: $0) }
        try store.main.write { db in
            try db.execute(
                sql: "UPDATE itinerary_items SET position='V',sync_version=sync_version+1 WHERE day_id=?",
                arguments: [d])
        }
        let collisions = try store.stops(day: d)
        XCTAssertEqual(collisions.map(\.id), ids.sorted())
        let extra = try store.insert(trip: trip, day: d, place: places[0], before: collisions[1].id)
        let ordered = try store.stops(day: d)
        XCTAssertEqual(ordered.map(\.id), [collisions[0].id, extra, collisions[1].id, collisions[2].id])
        try store.edit(
            ordered[1], duration: 50, fixed: nil, mode: .walk, manual: 30, previous: ordered[0].id, note: "人工时间")
        var list = try store.stops(day: d)
        XCTAssertEqual(schedule(list, start: 540, routes: [:])[1].inbound?.minutes, 30)
        try store.move(list[3], day: d, before: list[1].id)
        list = try store.stops(day: d)
        XCTAssertNil(schedule(list, start: 540, routes: [:])[2].inbound)
    }
    func testOfflineIndependentAccounting() throws {
        var day = FieldDay(["a"])
        try day.record("10", place: nil, people: 3)
        try day.record("1.27", place: "a", people: 2)
        try day.record("0.05", place: "a", people: 3)
        XCTAssertEqual(day.expenses.first?.shares, [334, 333, 333])
        XCTAssertEqual(day.expenses.filter { $0.place == "a" }.count, 2)
        for item in day.expenses { XCTAssertEqual(item.shares.reduce(0, +), item.minor) }
        for raw in ["", "0", "-1", "0.001", "1e4", "1,", " ", "2..3"] {
            XCTAssertThrowsError(try day.record(raw, place: "a", people: 2))
        }
    }
    func testCityAndLandmarkMatching() {
        XCTAssertEqual(PlaceQuery.words(city: "南京", name: " 南京博物院 "), "南京博物院")
        XCTAssertEqual(PlaceQuery.words(city: "南京", name: "总统府"), "南京 总统府")
        XCTAssertTrue(PlaceQuery.matches(city: "南京", name: "南京总统府", result: "总统府", locality: "南京市"))
        XCTAssertTrue(PlaceQuery.matches(city: "南京", name: "总统府", result: "南京总统府", locality: "南京"))
        XCTAssertFalse(PlaceQuery.matches(city: "南京", name: "总统府", result: "总统府", locality: "上海市"))
        XCTAssertFalse(PlaceQuery.matches(city: "南京", name: "总统府", result: "总统府", locality: ""))
        XCTAssertFalse(PlaceQuery.matches(city: "南京", name: "南京博物院", result: "南京博物院停车场", locality: "南京"))
    }
    func testSameNameNeverOverridesAnotherCityOrStreetNumber() {
        func match(_ address: String, _ city: String = "南京市") -> Bool {
            PlaceQuery.matchesBranch(
                city: "南京", name: "示例书店", address: "中山东路189号（地铁口）",
                result: "示例书店", locality: city, candidateAddress: address)
        }
        XCTAssertTrue(match("江苏省南京市玄武区中山东路１８９号一层"))
        XCTAssertFalse(match("南京市玄武区中山东路189号", "苏州"))
        XCTAssertFalse(match("中山东路188号"))
        XCTAssertFalse(match("中山西路189号"))
        XCTAssertFalse(match(""))
        XCTAssertFalse(match("中山东路189号", ""))
    }

    func testNavigationFallbackKeepsBothEndpoints() throws {
        let a = Point(32, 118, "GCJ02", "manual")
        let b = Point(33, 119, "GCJ02", "manual")
        let gps = Point(32, 118, "WGS84", "manual")
        let apple = Point(32, 118, "MapKit", "MKLocalSearch")
        let pair = Navigation.directions(to: b, name: "B", from: a, startName: "A", mode: .drive)
        XCTAssertEqual(pair.compactMap(\.scheme), ["iosamap", "https"])
        let web = try XCTUnwrap(URLComponents(url: pair[1], resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(web.first { $0.name == "from" }?.value, "118.0,32.0,A")
        XCTAssertEqual(web.first { $0.name == "to" }?.value, "119.0,33.0,B")
        XCTAssertTrue(Navigation.directions(to: gps, name: "B", from: a, mode: .walk).isEmpty)
        XCTAssertEqual(Navigation.directions(to: apple, name: "A", mode: .walk).compactMap(\.host), ["maps.apple.com"])
        let raw = Navigation.directions(to: gps, name: "A", mode: .walk)
        XCTAssertEqual(raw.compactMap(\.host), ["path", "maps.apple.com"])
        XCTAssertTrue(raw[0].absoluteString.contains("dev=1"))
        XCTAssertFalse(raw[0].absoluteString.contains("slat="))
    }

    func testNavigationURLModes() throws {
        func decode(_ link: URL?) throws -> [String: String] {
            let url = try XCTUnwrap(link)
            let q = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            return Dictionary(uniqueKeysWithValues: q.map { ($0.name, $0.value ?? "") })
        }
        let w = Point(30, 110, "WGS84", "manual")
        let g = Point(30, 110, "GCJ02", "manual")
        let m = Point(30, 110, "MapKit", "map-pin")
        let first = try decode(Navigation.amap(to: w, name: "A & B+ C#1", mode: .walk))
        XCTAssertNil(first["slat"])
        XCTAssertEqual(first["dname"], "A & B+ C#1")
        XCTAssertEqual(first["dev"], "1")
        XCTAssertEqual(first["t"], "2")
        let pair = try decode(Navigation.amap(to: g, name: "终点", from: g, startName: "起点", mode: .drive))
        XCTAssertEqual(pair["dev"], "0")
        XCTAssertNotNil(pair["slon"])
        XCTAssertEqual(pair["t"], "0")
        XCTAssertNil(Navigation.amap(to: g, name: "", from: w, mode: .drive))
        XCTAssertNil(Navigation.amap(to: m, name: "", mode: .drive))
        XCTAssertNil(Navigation.apple(to: g, mode: .walk))
        XCTAssertNotNil(Navigation.apple(to: m, mode: .transit))
        XCTAssertNil(Navigation.amapWeb(to: w, name: "", mode: .drive))
        XCTAssertNotNil(Navigation.amapWeb(to: g, name: "", mode: .drive))
        XCTAssertNil(Navigation.amap(to: Point(-91, 0, "GCJ02", "manual"), name: "", mode: .drive))
    }
    func testTenOfflineMaterialsAndArchive() throws {
        let file = dir.appendingPathComponent("private title.txt")
        try Data("假设为一则攻略".utf8).write(to: file)
        let files = try (0..<10).map { _ in try store.importMaterial(file) }
        XCTAssertEqual(Set(files).count, 10)
        XCTAssertEqual(try store.inboxFiles().count, 10)
        for f in files {
            XCTAssertNotNil(
                f.lastPathComponent.range(of: #"^\d{8}_\d{6}_[0-9A-F]{8}\.txt$"#, options: .regularExpression))
        }
        let impostor = dir.appendingPathComponent(files[0].lastPathComponent)
        try Data("other".utf8).write(to: impostor)
        XCTAssertThrowsError(try store.markProcessed(impostor))
        let linked = store.inbox.appendingPathComponent("alias.txt")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: impostor)
        XCTAssertThrowsError(try store.markProcessed(linked))
        XCTAssertTrue(FileManager.default.fileExists(atPath: impostor.path))
        try store.markProcessed(files[0])
        XCTAssertEqual(try store.inboxFiles().count, 9)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertThrowsError(try store.markProcessed(file))
    }
    func testMetadataAndSoftDeletion() throws {
        let id = try store.insert(trip: trip, day: days[0].id, place: places[0])
        let item = try store.stops(day: days[0].id)[0]
        try store.remove(item)
        try store.main.read { db in
            for (table, _) in Schema.tables {
                let cols = Set(try db.columns(in: table).map(\.name))
                XCTAssertTrue(
                    Set(["uuid", "created_at", "updated_at", "device_id", "sync_version", "deleted_at"]).isSubset(
                        of: cols))
            }
            let ops = try Row.fetchAll(
                db, sql: "SELECT * FROM change_log WHERE record_id=? ORDER BY seq", arguments: [id])
            XCTAssertEqual(ops.map { $0["operation"] as String }, ["upsert", "delete"])
            XCTAssertEqual(ops.map { $0["base_version"] as Int }, [0, 1])
            XCTAssertEqual(ops.map { $0["sync_version"] as Int }, [1, 2])
            XCTAssertEqual(try String.fetchOne(db, sql: "PRAGMA integrity_check"), "ok")
        }
    }
    func testRejectsLinkFromStagingToMain() throws {
        let other = dir.appendingPathComponent("shadow")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        for name in ["triptrack.sqlite", "staging.sqlite"] {
            try FileManager.default.createSymbolicLink(
                at: other.appendingPathComponent(name),
                withDestinationURL: dir.appendingPathComponent("triptrack.sqlite"))
        }
        XCTAssertThrowsError(try Store(home: other, agent: true))
    }
}
