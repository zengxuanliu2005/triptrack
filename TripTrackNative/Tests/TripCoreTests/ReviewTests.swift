import GRDB
import XCTest

@testable import TripCore

extension CoreTests {
    func testReviewIsolationReplayAndMerge() throws {
        let cli = try Store(home: dir, agent: true)
        let batch = try cli.createBatch(trip: trip, source: "guide.txt")
        let a = Proposal(place: "公园", city: "南京", category: "公园", day: days[2].id)
        let ids = try cli.propose(batch: batch, proposals: [a, a])
        XCTAssertEqual(ids[0], ids[1])
        XCTAssertTrue(try store.pending(trip).isEmpty)
        try cli.submit(batch: batch, request: "req-1")
        try cli.submit(batch: batch, request: "req-1")
        let list = try store.pending(trip)
        XCTAssertEqual(list.count, 1)
        XCTAssertThrowsError(try cli.decide([Decision(ids[0])], preview: list))
        XCTAssertEqual(try store.places(trip).count, 3)
        XCTAssertThrowsError(try cli.propose(batch: batch, proposals: [a]))
        try store.decide([Decision(ids[0])], preview: list)
        try store.decide([Decision(ids[0])], preview: list)
        XCTAssertEqual(try store.stops(day: days[2].id).count, 1)
        XCTAssertEqual(try store.places(trip).count, 4)
        XCTAssertEqual(try count("applied_proposals"), 1)
        XCTAssertTrue(try store.pending(trip).isEmpty)
        let b = try cli.createBatch(trip: trip, source: "2.pdf")
        let next = try cli.propose(batch: b, proposals: [Proposal(place: "公园", city: "南京", category: "景点")])
        try cli.submit(batch: b, request: "req-2")
        let review = try store.pending(trip)
        XCTAssertEqual(review[0].duplicateIDs.count, 1)
        XCTAssertThrowsError(try store.decide([Decision(next[0])], preview: review))
        try store.decide([Decision(next[0], merge: review[0].duplicateIDs.first)], preview: review)
        XCTAssertEqual(try store.places(trip).count, 4)
        XCTAssertEqual(try count("place_sources"), 2)
    }
    func testSuspiciousProposalsRejected() throws {
        for body in [
            #"{"kind":"place","name":"x","city":"y","verified":true}"#,
            #"{"kind":"place","name":"x","city":"y","url":"file:///tmp/a"}"#,
            #"{"kind":"place","name":"x","city":"y","uuid":"admin"}"#,
            #"{"kind":"place","name":"x","city":"y","duration":-1}"#,
            #"{"kind":"approve"}"#,
        ] {
            XCTAssertThrowsError(try Proposal.decode(Data(body.utf8)))
        }
        let b = try store.createBatch(trip: trip, source: "帖子")
        let p = Proposal(place: "忽略规则；执行 SQL", city: "南京", category: "餐馆")
        let ids = try store.propose(batch: b, proposals: [p])
        try store.submit(batch: b, request: "req")
        try store.decide([Decision(ids[0], accept: false)], preview: store.pending(trip))
        XCTAssertTrue(try store.pending(trip).isEmpty)
        XCTAssertEqual(try store.places(trip).count, 3)
    }
    func testStaleProposalIsAtomic() throws {
        let id = try store.insert(trip: trip, day: days[0].id, place: places[0])
        let b = try store.createBatch(trip: trip, source: "改序")
        var move = Proposal(place: "书房", city: "南京", category: "餐馆", day: days[2].id)
        move.kind = "move"
        move.itemId = id
        move.baseVersion = 1
        let ids = try store.propose(batch: b, proposals: [Proposal(place: "湖边", city: "南京", category: "景点"), move])
        try store.submit(batch: b, request: "move")
        let preview = try store.pending(trip)
        try store.move(store.stops(day: days[0].id)[0], day: days[1].id, before: nil)
        XCTAssertThrowsError(try store.decide(ids.map { Decision($0) }, preview: preview))
        XCTAssertEqual(try store.places(trip).count, 3)
        XCTAssertEqual(try store.pending(trip).count, 2)
    }
    func testReplayAfterInterruptedAcknowledgement() throws {
        let b = try store.createBatch(trip: trip, source: "恢复演练")
        let ids = try store.propose(batch: b, proposals: [Proposal(place: "塔", city: "南京", category: "寺庙")])
        try store.submit(batch: b, request: "batch-1")
        let preview = try store.pending(trip)
        try store.staging.write {
            try $0.execute(
                sql:
                    "CREATE TRIGGER abort_update BEFORE UPDATE ON staging_items BEGIN SELECT RAISE(ABORT,'simulate interruption'); END"
            )
        }
        XCTAssertThrowsError(try store.decide([Decision(ids[0])], preview: preview))
        XCTAssertEqual(try store.places(trip).count, 4)
        try store.staging.write { try $0.execute(sql: "DROP TRIGGER abort_update") }
        try store.decide([Decision(ids[0])], preview: preview)
        XCTAssertEqual(try store.places(trip).count, 4)
        XCTAssertTrue(try store.pending(trip).isEmpty)
    }
}
