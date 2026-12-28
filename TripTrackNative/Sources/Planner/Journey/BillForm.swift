import SwiftUI
import TripCore

struct BillDraft: Identifiable {
    let id = UUID()
    var stop: String? = nil
    var leg: FareLeg? = nil
    var previous: FieldEvent? = nil
    var payment: Payment? = nil
    var currency: String? = nil
}
struct LastBill: Codable {
    var category, payer, currency: String
    var split: String
    var people: [String]
}
struct BillForm: View {
    @ObservedObject var model: TravelModel
    let draft: BillDraft
    @Environment(\.dismiss) var dismiss
    @State private var amount = ""
    @State private var payer = ""
    @State private var selected = Set<String>()
    @State private var allocations = [String: String]()
    @State private var split = "均摊"
    @State private var currency = "CNY"
    @State private var category = "餐饮"
    @State private var note = ""
    @State private var station = ""
    @State private var error = ""
    @State private var kind = Bill.Kind.cost
    @State private var time = Date()
    @State private var initialized = false
    @FocusState private var editing: Bool
    @AppStorage("bill.currency") private var defaultCurrency = "CNY"
    @AppStorage("bill.reuse") private var reuse = true
    @State private var expanded = false
    @State private var route: FareLeg?
    @State private var vehicle: String?
    private var isFare: Bool { draft.leg != nil || draft.previous?.bill?.leg != nil }
    private var dayLegs: [FareLeg] { model.state?.legs(draft.previous?.day ?? model.dayID) ?? [] }
    private var people: [Member] { model.state?.plan.members ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                Text(draft.previous == nil ? (isFare ? "记车费" : "记一笔") : "编辑账单").font(.headline)
                Spacer()
                Button("保存", action: save).buttonStyle(.borderedProminent)
                    #if os(iOS)
                        .foregroundStyle(.black)
                    #endif
                    .keyboardShortcut(.defaultAction)
            }
            if let route {
                Label(route.title, systemImage: "arrow.triangle.turn.up.right.diamond").font(
                    .subheadline.weight(.medium)
                ).lineLimit(2)
            }
            HStack {
                Picker("币种", selection: $currency) { ForEach(Money.supported, id: \.self) { Text($0) } }.labelsHidden()
                    .fixedSize()
                TextField("0", text: $amount).font(.system(size: 35, weight: .semibold, design: .rounded)).focused(
                    $editing
                )
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #else
                    .textFieldStyle(.plain)
                #endif
            }.padding(12).background(Color.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
            if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red) }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if kind != .paid {
                        if !isFare { categoryButtons(Bill.categories, transport: false) }
                        if category == "交通" {
                            if !isFare { Divider() }
                            categoryButtons(Bill.transport, transport: true)
                        }
                    }
                    DisclosureGroup(isExpanded: $expanded) {
                        extras.padding(.top, 12)
                    } label: {
                        let person = model.state?.name(payer) ?? ""
                        HStack {
                            Text(
                                person + " · "
                                    + (kind == .paid ? "结算" : split == "个人" ? "个人" : "\(selected.count) 人" + split)
                            )
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text("更多").font(.subheadline)
                        }
                    }
                    .onChange(of: expanded) { _, open in if open { editing = false } }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(18).frame(minWidth: 300, minHeight: 380)
            #if os(macOS)
                .frame(width: 450, height: expanded ? 554 : (category == "交通" && !isFare ? 500 : 380))
            #endif
            .onAppear(perform: initialize)
            .onChange(of: kind) { old, new in
                if new == .paid && selected.count != 1 { selected = [] }
                if old == .paid && new != .paid { selected = Set(people.map(\.id)) }
            }
    }
    private func categoryButtons(_ choices: [String], transport: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
            ForEach(choices, id: \.self) { title in
                let active = transport ? vehicle == title : category == title
                Button {
                    if transport {
                        vehicle = title
                    } else {
                        category = title
                        if title != "交通" {
                            route = nil
                            vehicle = nil
                        }
                    }
                } label: {
                    Text(title).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(active ? Color.black : Color.primary)
                        .background(
                            active ? Color(red: 0.06, green: 0.86, blue: 0.88) : Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
    private var extras: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("类型", selection: $kind) {
                ForEach(Bill.Kind.allCases.filter { !isFare || $0 != .paid }, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            Picker(kind == .refund ? "退款收到人" : "付款人", selection: $payer) {
                ForEach(people) { m in Text(m.name).tag(m.id) }
            }
            if kind == .paid {
                Picker("收款人", selection: Binding(get: { selected.first ?? "" }, set: { selected = [$0] })) {
                    Text("选择成员").tag("")
                    ForEach(people.filter { $0.id != payer }) { m in Text(m.name).tag(m.id) }
                }
            } else {
                Picker("分摊方式", selection: $split) {
                    ForEach(["个人", "均摊", "比例", "指定金额"], id: \.self) { Text($0) }
                }.pickerStyle(.segmented)
                if split != "个人" { participantRows }
            }
            Divider()
            if !isFare && category == "交通" && kind != .paid && !dayLegs.isEmpty {
                Picker("关联路段", selection: $route) {
                    Text("无").tag(FareLeg?.none)
                    ForEach(dayLegs) { r in Text(r.title).tag(Optional(r)) }
                }
            }
            if route == nil {
                Picker("关联地点", selection: $station) {
                    Text("独立记账").tag("")
                    if !station.isEmpty, !model.rows.contains(where: { $0.id == station }),
                        let retained = model.state?.stop(station)
                    {
                        Text(retained.title).tag(station)
                    }
                    ForEach(model.rows) { r in Text(r.title).tag(r.id) }
                }
            }
            DatePicker("时间", selection: $time)
            TextField("消费说明（选填）", text: $note, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder)
        }
    }
    var participantRows: some View {
        ForEach(people) { m in
            HStack {
                Button {
                    if selected.contains(m.id) { selected.remove(m.id) } else { selected.insert(m.id) }
                } label: {
                    Label(m.name, systemImage: selected.contains(m.id) ? "checkmark.circle.fill" : "circle")
                }.buttonStyle(.plain)
                Spacer()
                if selected.contains(m.id) && split != "均摊" {
                    TextField(
                        split == "比例" ? "权重" : "金额",
                        text: Binding(get: { allocations[m.id] ?? "" }, set: { allocations[m.id] = $0 })
                    ).frame(width: 100).textFieldStyle(.roundedBorder)
                }
            }
        }
    }
    func initialize() {
        guard !initialized, let state = model.state else { return }
        initialized = true
        let last = reuse ? (try? model.store.meta("recent/" + state.plan.id, LastBill.self)) : nil
        currency = draft.currency ?? defaultCurrency
        if !Money.supported.contains(currency) { currency = "CNY" }
        let first = people.first?.id ?? ""
        payer = people.first(where: { $0.id == last?.payer })?.id ?? first
        category = last?.category ?? "餐饮"
        split = last?.split ?? (people.count == 1 ? "个人" : "均摊")
        selected = Set(people.map(\.id))
        if let last {
            let s = selected.intersection(last.people)
            if !s.isEmpty { selected = s }
        }
        station = draft.stop ?? ""
        route = draft.leg ?? draft.previous?.bill?.leg
        if route != nil { category = "交通" }
        vehicle = draft.previous?.bill?.vehicle
        expanded = draft.previous != nil || draft.payment != nil
        if let b = draft.previous?.bill {
            currency = b.currency
            amount = Money.plain(b.amount, currency)
            split = "指定金额"
            payer = b.payer
            category = b.category
            note = b.memo
            kind = b.kind
            time = b.time
            selected = Set(b.shares.keys)
            allocations = b.shares.mapValues { Money.plain($0, currency) }
        }
        if let p = draft.payment {
            kind = .paid
            amount = Money.plain(p.amount, currency)
            payer = p.from
            selected = [p.to]
        }
        editing = true
    }
    func save() {
        guard let s = model.state else { return }
        do {
            let n = try Money.parse(amount, currency)
            let participants = people.filter { selected.contains($0.id) }
            let shares: [String: Int]
            if kind == .paid {
                try require(participants.count == 1, "请选择一名收款人")
                shares = [participants[0].id: n]
            } else if split == "个人" {
                shares = [payer: n]
            } else if split == "指定金额" {
                var map = [String: Int]()
                for m in participants {
                    let raw = allocations[m.id] ?? ""
                    map[m.id] = (raw == Money.plain(0, currency) || raw == "0") ? 0 : try Money.parse(raw, currency)
                }
                shares = map
            } else {
                let weights = participants.map { ($0.id, split == "均摊" ? 1 : Int(allocations[$0.id] ?? "") ?? 0) }
                shares = try Bill.split(n, weights: weights)
            }
            var bill = Bill(
                id: draft.previous?.bill?.id ?? UUID().uuidString, amount: n, currency: currency, payer: payer,
                category: kind == .paid ? "结算" : category, memo: note, kind: kind, shares: shares, time: time)
            if category == "交通" && kind != .paid {
                bill.leg = route
                bill.vehicle = vehicle
            }
            try model.store.record(
                s, bill: bill, day: draft.previous?.day ?? model.day?.id,
                station: station.isEmpty || bill.leg != nil ? nil : station)
            if kind == .cost {
                let preset = LastBill(
                    category: category, payer: payer, currency: currency, split: split == "个人" ? "个人" : "均摊",
                    people: Array(shares.keys))
                try? model.store.saveMeta("recent/" + s.plan.id, preset)
            }
            try model.select(s.plan)
            model.notify("已记下 " + Money.show(n, currency))
            dismiss()
        } catch { self.error = (error as? TripError)?.errorDescription ?? "未能保存，请重试" }
    }
}
