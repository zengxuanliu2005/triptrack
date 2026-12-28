import Foundation
import XCTest

@testable import TripCore

extension JourneyTests {
    func testRoundingAndCurrencies() throws {
        XCTAssertEqual(try Money.parse("1.9", "CNY"), 190)
        XCTAssertEqual(try Money.parse("165", "JPY"), 165)
        XCTAssertEqual(try Money.parse("12.005", "BHD"), 12005)
        for v in ["0", "-1", "NaN", "2.03.9", "0.005", "  ", "1e3"] { XCTAssertThrowsError(try Money.parse(v, "CNY")) }
        XCTAssertThrowsError(try Money.parse("5.5", "JPY"))
        XCTAssertEqual(try Money.converted(220, from: "JPY", to: "CNY", rate: Decimal(string: "0.05")!), 1100)
        XCTAssertEqual(try Bill.split(100, weights: [("A", 1), ("B", 1), ("C", 1)]), ["A": 34, "B": 33, "C": 33])
        XCTAssertEqual(try Bill.split(100, weights: [("A", 1), ("B", 2)]), ["A": 33, "B": 67])
        XCTAssertThrowsError(try Bill.split(100, weights: [("A", 1), ("A", 1)]))
    }
    func testBillsRefundsAndActualSettlement() throws {
        let a = plan.members[0].id
        let b = plan.members[1].id
        let d = plan.days[0].id
        let station = plan.stops[0].id
        for k in [Bill.Kind.cost, .refund] {
            let n = k == .refund ? 200 : 1000
            let item = Bill(
                amount: n, currency: "CNY", payer: a, category: "餐饮", memo: "=1+3", kind: k,
                shares: [a: n / 2, b: n / 2])
            try phone.record(phone.state(plan), bill: item, day: d, station: station)
        }
        let first = try phone.state(plan)
        XCTAssertEqual(first.bills.filter { $0.station == station }.count, 2)
        let total = try XCTUnwrap(first.totals["CNY"])
        XCTAssertEqual(total.net, 800)
        XCTAssertEqual(total.payments.first?.from, b)
        XCTAssertEqual(total.payments.first?.to, a)
        XCTAssertEqual(total.payments.first?.amount, 400)
        XCTAssertTrue(String(decoding: first.csv(), as: UTF8.self).contains("'=1+3"))
        try phone.record(
            first, bill: Bill(amount: 400, currency: "CNY", payer: b, category: "结算", kind: .paid, shares: [a: 400]),
            day: d, station: nil)
        let settled = try phone.state(plan)
        XCTAssertTrue(settled.totals["CNY"]!.payments.isEmpty)
        XCTAssertEqual(settled.totals["CNY"]?.net, 800)
        XCTAssertThrowsError(try settled.equivalent(settled.totals))
        try mac.merge(settled.events, plan: plan)
        try mac.budget(mac.state(plan), TripBudget(minor: 2500, currency: "JPY", rates: ["CNY": 20]))
        let final = try mac.state(plan)
        XCTAssertEqual(try final.equivalent(final.totals), 160)
        let id = try mac.recover(TravelFile.wrap(JourneyBackup(final)))
        let copy = try mac.state(mac.plan(id))
        XCTAssertEqual(copy.totals["CNY"]?.net, 800)
        XCTAssertTrue(copy.totals["CNY"]!.payments.isEmpty)
        XCTAssertEqual(Set(copy.totals["CNY"]!.balance.keys), Set(copy.plan.members.map(\.id)))
    }
    func testTenThousandPersistedExpenses() throws {
        let a = plan.members[0].id
        let b = plan.members[1].id
        let device = try mac.deviceID
        let events = (1...10000).map { n -> FieldEvent in
            let bill = Bill(amount: 101, currency: "CNY", payer: a, category: "交通", shares: [a: 51, b: 50])
            return FieldEvent(
                id: UUID().uuidString, device: device, trip: plan.id, generation: plan.generation, seq: n,
                key: "bill/" + bill.id, parents: [], day: plan.days[n % 7].id, station: nil, base: nil, time: Date(),
                value: .bill(bill))
        }
        XCTAssertEqual(try mac.merge(events, plan: plan), 10000)
        let reopened = try Store(home: root.appendingPathComponent("Mac"))
        let state = try reopened.state(plan)
        let s = try XCTUnwrap(state.totals["CNY"])
        XCTAssertEqual(s.net, 1_010_000)
        XCTAssertEqual(s.categories["交通"], 1_010_000)
        XCTAssertEqual(s.days.count, 7)
        XCTAssertEqual(s.cities.count, 3)
        XCTAssertEqual(s.payments.first?.amount, 500000)
        XCTAssertEqual(s.balance.values.reduce(0, +), 0)
    }

    func testTransportBelongsToLegNotStation() throws {
        let day = plan.days[0].id
        let s = try phone.state(plan)
        let rows = s.itinerary(day)
        let first = try XCTUnwrap(s.legs(day).first)
        XCTAssertEqual(first.title, "寺 → 桥")
        let a = plan.members[0].id
        let b = plan.members[1].id
        for vehicle in ["打车", "地铁"] {
            var bill = Bill(amount: 450, currency: "CNY", payer: a, category: "交通", shares: [a: 225, b: 225])
            bill.leg = first
            bill.vehicle = vehicle
            let current = try phone.state(plan)
            XCTAssertThrowsError(try phone.record(current, bill: bill, day: day, station: rows[1].id))
            XCTAssertThrowsError(try phone.record(current, bill: bill, day: plan.days[1].id, station: nil))
            try phone.record(current, bill: bill, day: day, station: nil)
        }
        let before = try phone.state(plan)
        XCTAssertEqual(before.impact(rows[1]).bills, 0)
        try phone.removeStop(before, rows[1], keepRecords: false)
        let later = try phone.state(plan)
        XCTAssertEqual(later.legs(day).first?.title, "寺 → 茶室")
        XCTAssertEqual(later.totals["CNY"]?.categories["交通"], 900)
        XCTAssertEqual(later.bills.filter { $0.bill?.leg == first }.count, 2)
        let csv = String(decoding: later.csv(), as: UTF8.self)
        XCTAssertTrue(csv.contains("交通 · 地铁") && csv.contains(first.title))
        try mac.merge(later.events, plan: plan)
        let copy = try mac.state(plan)
        XCTAssertEqual(copy.totals["CNY"]?.payments.first?.amount, 450)
        let restored = try mac.recover(TravelFile.wrap(JourneyBackup(copy)))
        let state = try mac.state(mac.plan(restored))
        let fare = try XCTUnwrap(state.bills.first?.bill?.leg)
        XCTAssertEqual(fare.title, first.title)
        XCTAssertNotEqual(fare.from, first.from)
        XCTAssertNotNil(state.stop(fare.to))
    }
    func testFareSkipsSkippedStationAndKeepsOrdinaryBillsCompatible() throws {
        let day = plan.days[0].id
        let s = try phone.state(plan)
        try phone.mark(s, s.itinerary(day)[1], .skipped)
        let edited = try phone.state(plan)
        XCTAssertEqual(edited.legs(day).map(\.title), ["寺 → 茶室"])
        let a = plan.members[0].id
        var bill = Bill(amount: 300, currency: "CNY", payer: a, category: "门票", shares: [a: 300])
        let raw = try Codec.data(bill)
        XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("\"leg\""))
        XCTAssertNil(try JSONDecoder().decode(Bill.self, from: raw).leg)
        bill.leg = edited.legs(day).first
        XCTAssertThrowsError(try bill.validate())
        XCTAssertTrue(Bill.categories.contains("交通"))
        XCTAssertTrue(Bill.transport.contains("地铁"))
    }
}
