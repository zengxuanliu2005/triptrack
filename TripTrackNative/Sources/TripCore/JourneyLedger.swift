import Foundation

package enum Money {
    package static let supported = [
        "CNY", "HKD", "MOP", "TWD", "USD", "JPY", "KRW", "EUR", "GBP", "CHF", "CAD", "AUD", "NZD", "MYR", "SGD", "THB",
        "IDR", "VND", "INR", "AED", "BHD", "KWD",
    ]
    package static func precision(_ currency: String) -> Int {
        switch currency {
        case "JPY", "KRW", "VND": return 0
        case "BHD", "KWD": return 3
        default: return 2
        }
    }
    static func scale(_ currency: String) -> Int { [1, 10, 100, 1000][precision(currency)] }
    package static func parse(_ raw: String, _ currency: String) throws -> Int {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        let digits = precision(currency)
        try require(
            (1...2).contains(parts.count)
                && parts.allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } } && s.count <= 16,
            "请输入有效的正数金额")
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        try require(fraction.count <= digits, "\(currency) 最多保留 \(digits) 位小数")
        let padded = s.prefix(while: { $0 != "." }) + fraction + String(repeating: "0", count: digits - fraction.count)
        guard let n = Int(padded), n > 0, n <= 999_999_999_999 else { throw TripError("金额必须大于零且不超过上限") }
        return n
    }
    package static func plain(_ n: Int, _ c: String) -> String {
        let base = UInt(scale(c))
        let decimals = precision(c)
        let tail = String(n.magnitude % base)
        let suffix = decimals > 0 ? "." + String(repeating: "0", count: decimals - tail.count) + tail : ""
        return (n < 0 ? "-" : "") + String(n.magnitude / base) + suffix
    }
    package static func show(_ n: Int, _ c: String) -> String { c + " " + plain(n, c) }
    package static func converted(_ n: Int, from: String, to: String, rate: Decimal) throws -> Int {
        try require(rate > 0 && rate <= 1_000_000, "汇率无效")
        var d = Decimal(n) * rate * Decimal(scale(to)) / Decimal(scale(from))
        var rounded = Decimal()
        NSDecimalRound(&rounded, &d, 0, .plain)
        try require(rounded <= Decimal(Int.max) && rounded >= Decimal(Int.min), "换算金额过大")
        return NSDecimalNumber(decimal: rounded).intValue
    }
}
package struct FareLeg: Codable, Hashable, Identifiable {
    package let from, to, origin, destination: String
    package var id: String { from + "/" + to }
    package var title: String { origin + " → " + destination }
    package init(_ a: FieldStop, _ b: FieldStop) {
        from = a.id
        to = b.id
        origin = a.title
        destination = b.title
    }
    func check() throws {
        try require(from != to && UUID(uuidString: from) != nil && UUID(uuidString: to) != nil, "车费起终点无效")
        _ = try clean(origin, 500)
        _ = try clean(destination, 500)
    }
}
extension TravelState {
    package func legs(_ day: String) -> [FareLeg] {
        let ordered = itinerary(day).filter { visit($0.id)?.state != .skipped }
        return zip(ordered, ordered.dropFirst()).map(FareLeg.init)
    }
}
package struct Bill: Codable, Identifiable {
    package static let categories = ["餐饮", "交通", "门票", "住宿", "购物", "停车", "娱乐", "其他"]
    package static let transport = ["打车", "地铁", "公交", "火车", "高铁", "轮渡", "油费", "其他"]
    package var leg: FareLeg?
    package var vehicle: String?
    package var label: String { vehicle.map { "交通 · " + $0 } ?? category }

    package enum Kind: String, Codable, CaseIterable {
        case cost = "支出"
        case refund = "退款"
        case paid = "已结算"
    }
    package let id: String
    package var amount: Int
    package var currency: String
    package var payer: String
    package var category: String
    package var memo: String
    package var kind: Kind
    package var shares: [String: Int]
    package var time: Date
    package var signed: Int { kind == .refund ? -amount : amount }
    package init(
        id: String = UUID().uuidString, amount: Int, currency: String, payer: String, category: String,
        memo: String = "", kind: Kind = .cost, shares: [String: Int], time: Date = Date()
    ) {
        self.id = id
        self.amount = amount
        self.currency = currency
        self.payer = payer
        self.category = category
        self.memo = memo
        self.kind = kind
        self.shares = shares
        self.time = time
    }
    package static func split(_ amount: Int, weights: [(String, Int)]) throws -> [String: Int] {
        try require(
            (1...999_999_999_999).contains(amount) && (1...100).contains(weights.count)
                && weights.allSatisfy { (1...1_000_000).contains($0.1) }
                && Set(weights.map { $0.0 }).count == weights.count, "请检查分摊成员及比例（正整数）")
        let sum = weights.reduce(0) { $0 + $1.1 }
        var shares = [String: Int]()
        var remainders = [(index: Int, value: Int)]()
        for (i, w) in weights.enumerated() {
            let n = w.1 * amount
            shares[w.0] = n / sum
            remainders.append((i, n % sum))
        }
        let remaining = amount - shares.values.reduce(0, +)
        remainders.sort { a, b in a.value == b.value ? a.index < b.index : a.value > b.value }
        for r in remainders.prefix(remaining) { shares[weights[r.index].0, default: 0] += 1 }
        return shares
    }
    package func validate() throws {
        try require(
            UUID(uuidString: id) != nil && UUID(uuidString: payer) != nil && Money.supported.contains(currency)
                && (1...999_999_999_999).contains(amount), "账单金额、币种或付款人无效")
        try require(
            (1...100).contains(shares.count)
                && shares.allSatisfy { UUID(uuidString: $0.key) != nil && $0.value >= 0 && $0.value <= amount }
                && shares.values.reduce(0, +) == amount, "分摊之和必须与金额一致")
        try require(kind != .paid || (shares.count == 1 && shares[payer] == nil), "请选择实际收款人")
        if let leg {
            try leg.check()
            try require(kind != .paid && category == "交通", "路段费用请选择交通")
        }
        if let vehicle { try require(category == "交通" && Self.transport.contains(vehicle), "请检查交通分类") }
        _ = try clean(category, 50)
        _ = try clean(memo, 1000, optional: true)
    }
}
package struct TripBudget: Codable {
    package var minor: Int
    package var currency: String
    package var rates: [String: Decimal]
    package init(minor: Int, currency: String, rates: [String: Decimal] = [:]) {
        self.minor = minor
        self.currency = currency
        self.rates = rates
    }
    func validate() throws {
        try require(
            (0...999_999_999_999).contains(minor) && Money.supported.contains(currency)
                && rates.allSatisfy { Money.supported.contains($0.key) && $0.value > 0 && $0.value <= 1_000_000 },
            "请核对预算和汇率")
    }
}
package struct Payment: Identifiable {
    package let from, to: String
    package let amount: Int
    package var id: String { from + "/" + to }
}
package struct CurrencySummary {
    package var net = 0
    package var paid = [String: Int]()
    package var owed = [String: Int]()
    package var balance = [String: Int]()
    package var categories = [String: Int]()
    package var days = [String: Int]()
    package var cities = [String: Int]()
    package var payments: [Payment] {
        var creditors = balance.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        let debtors = balance.filter { $0.value < 0 }.sorted { $0.key < $1.key }
        var i = 0
        var result = [Payment]()
        for (who, debt) in debtors {
            var remaining = -debt
            while remaining > 0 && i < creditors.count {
                let value = min(creditors[i].1, remaining)
                result.append(Payment(from: who, to: creditors[i].0, amount: value))
                remaining -= value
                creditors[i].1 -= value
                if creditors[i].1 == 0 { i += 1 }
            }
        }
        return result
    }
    mutating func add(_ bill: Bill, day: String, city: String) {
        if bill.kind != .paid {
            net += bill.signed
            paid[bill.payer, default: 0] += bill.signed
            days[day, default: 0] += bill.signed
            cities[city, default: 0] += bill.signed
            categories[bill.category, default: 0] += bill.signed
        }
        balance[bill.payer, default: 0] += bill.signed
        for (member, n) in bill.shares {
            let value = bill.kind == .refund ? -n : n
            if bill.kind != .paid { owed[member, default: 0] += value }
            balance[member, default: 0] -= value
        }
    }
}
extension FieldEvent {
    package var bill: Bill? {
        if case .bill(let b) = value { return b }
        return nil
    }
}
extension TravelState {
    package var budget: TripBudget {
        if case .budget(let b) = current("budget") { return b }
        return TripBudget(minor: 0, currency: plan.trip.baseCurrency)
    }
    package var bills: [FieldEvent] {
        activeEvents.filter { $0.bill != nil }.sorted { ($0.bill?.time ?? $0.time) > ($1.bill?.time ?? $1.time) }
    }
    package func name(_ id: String) -> String {
        plan.members.first { $0.id == id }?.name ?? "已移除成员 " + String(id.prefix(6))
    }
    package var totals: [String: CurrencySummary] {
        let byDay = Dictionary(uniqueKeysWithValues: plan.days.map { ($0.id, $0) })
        var sums = [String: CurrencySummary]()
        for event in bills {
            guard let b = event.bill else { continue }
            let d = byDay[event.day ?? ""]
            sums[b.currency, default: CurrencySummary()].add(b, day: d?.date ?? "未关联", city: d?.city ?? "未关联")
        }
        return sums
    }
    package func equivalent(_ totals: [String: CurrencySummary]) throws -> Int {
        let config = budget
        var total = 0
        for (c, s) in totals where s.net != 0 {
            guard let rate = c == config.currency ? Decimal(1) : config.rates[c] else {
                throw TripError("请先补充 \(c) 汇率")
            }
            let n = try Money.converted(s.net, from: c, to: config.currency, rate: rate)
            let (sum, overflow) = total.addingReportingOverflow(n)
            try require(!overflow, "总额超出范围")
            total = sum
        }
        return total
    }
    package func csv() -> Data {
        func quote(_ s: String) -> String {
            let safe =
                s.trimmingCharacters(in: .whitespacesAndNewlines).first.map { "=+-@".contains($0) } == true
                ? "'" + s : s
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let days = Dictionary(uniqueKeysWithValues: plan.days.map { ($0.id, $0) })
        let names = Dictionary(
            uniqueKeysWithValues: plan.stops.compactMap { s -> (String, String)? in
                guard let p = plan.places.first(where: { $0.id == s.placeId }) else { return nil }
                return (s.id, p.name)
            })
        let iso = ISO8601DateFormatter()
        var lines = ["日期,城市,类型,类别,地点或路段,币种,金额,支付人或退款接收人,分摊,备注,记录时间"]
        for event in bills {
            guard let b = event.bill else { continue }
            let d = days[event.day ?? ""]
            let people = b.shares.keys.sorted().map { name($0) + " " + Money.plain(b.shares[$0]!, b.currency) }.joined(
                separator: " / ")
            let stop = event.station ?? ""
            var title = names[stop] ?? ""
            if case .addition(let s) = current("add/" + stop) { title = s.title }
            if case .replacement(let s) = current("replace/" + stop) { title = s.title }
            var cells = [d?.date ?? "", d?.city ?? "", b.kind.rawValue, b.label, b.leg?.title ?? title, b.currency].map(
                quote)
            cells.append(Money.plain(b.signed, b.currency))
            cells += [name(b.payer), people, b.memo, iso.string(from: b.time)].map(quote)
            lines.append(cells.joined(separator: ","))
        }
        return Data(("\u{feff}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }
}
extension Store {
    package func record(_ state: TravelState, bill: Bill, day: String?, station: String?) throws {
        try bill.validate()
        let people = Set(state.plan.members.map(\.id))
        try require(people.contains(bill.payer) && Set(bill.shares.keys).isSubset(of: people), "请核对成员")
        if let day { try require(state.plan.days.contains { $0.id == day }, "日期无效") }
        if let leg = bill.leg {
            let previous = state.heads["bill/" + bill.id]?.first
            let preserved = previous?.day == day && previous?.bill?.leg == leg
            try require(
                station == nil && day != nil && (preserved || state.legs(day ?? "").contains(leg)), "路段已变更，请核对起终点")
        }
        if let station {
            let attached = state.heads["bill/" + bill.id]?.first
            let retained = attached?.station == station && attached?.day == day && attached?.bill != nil
            try require(retained || state.itinerary(day ?? "").contains { $0.id == station }, "请核对关联站点")
        }
        try save(state, key: "bill/" + bill.id, value: .bill(bill), day: day, station: station)
    }
    package func budget(_ state: TravelState, _ setting: TripBudget) throws {
        try require(try deviceID == state.plan.writer, "仅 Mac 可设置预算")
        try setting.validate()
        try save(state, key: "budget", value: .budget(setting))
    }
}
