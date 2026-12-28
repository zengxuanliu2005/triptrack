import SwiftUI
import TripCore
import UniformTypeIdentifiers

struct LedgerView: View {
    @ObservedObject var model: TravelModel
    @State private var budget = false
    @State private var grouping = "类别"
    @State private var query = ""
    @State private var onlyDay = false
    @State private var limit = 40
    @State private var deletion: FieldEvent?
    @State private var showExport = false
    @State private var file: TripFileDocument?
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("账本").font(.title2.bold())
                Spacer()
                #if os(macOS)
                    Button("预算与汇率") { budget = true }
                    Button("导出 CSV") {
                        if let s = model.state {
                            file = TripFileDocument(s.csv())
                            showExport = true
                        }
                    }
                    Button("记一笔", systemImage: "plus") { model.billDraft = BillDraft() }.buttonStyle(Primary())
                #else
                    Button("记一笔") { model.billDraft = BillDraft() }.buttonStyle(.borderedProminent)
                #endif
            }.padding(.horizontal).frame(minHeight: 40)
            if let state = model.state {
                #if os(macOS)
                    Divider()
                    HStack(alignment: .top, spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 15) { totals(state, state.totals) }.padding(18)
                        }.frame(width: 340)
                        Divider()
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    TextField("搜索地点、分类、备注", text: $query).textFieldStyle(.roundedBorder)
                                    Toggle("当天", isOn: $onlyDay).fixedSize()
                                }
                                if onlyDay { DayChooser(model: model) }
                                transactions(state)
                            }.padding(20)
                        }.background(Color.paper)
                    }
                #else
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            totals(state, state.totals)
                            HStack {
                                TextField("搜索类别或备注", text: $query).textFieldStyle(.roundedBorder)
                                Toggle("当天", isOn: $onlyDay).fixedSize()
                            }
                            if onlyDay { DayChooser(model: model) }
                            transactions(state)
                        }.padding()
                    }
                #endif
            }
        }
        .confirmationDialog(
            "确认移除这笔账？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
            presenting: deletion
        ) { e in
            Button("移除", role: .destructive) {
                if let state = model.state {
                    model.action {
                        try model.store.save(state, key: e.key, value: .removed, day: e.day, station: e.station)
                    }
                }
            }
        }
        .sheet(isPresented: $budget) { BudgetForm(model: model) }
        .fileExporter(
            isPresented: $showExport, document: file, contentType: .commaSeparatedText, defaultFilename: "TripTrack-账本"
        ) { r in
            if case .failure(let err) = r { model.fail(err) }
        }
    }
    @ViewBuilder func totals(_ s: TravelState, _ all: [String: CurrencySummary]) -> some View {
        let budget = s.budget
        VStack(alignment: .leading, spacing: 6) {
            if let amount = try? s.equivalent(all) {
                Text("旅行净支出 · " + budget.currency).font(.caption)
                Text(Money.plain(amount, budget.currency)).font(.largeTitle.bold()).monospacedDigit()
                if budget.minor > 0 {
                    ProgressView(value: min(1, max(0, Double(amount) / Double(budget.minor)))).tint(.teal)
                    Text(
                        "预算 " + Money.show(budget.minor, budget.currency) + " · "
                            + (amount > budget.minor ? "超出 " : "剩余 ")
                            + Money.plain(abs(budget.minor - amount), budget.currency))
                }
            } else {
                Text("请在 Mac 补充汇率后查看合计。各币种单独统计。")
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(
            .teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        if !all.isEmpty {
            Picker("明细", selection: $grouping) { ForEach(["类别", "日期", "城市", "成员"], id: \.self) { Text($0) } }
                .pickerStyle(.segmented)
            ForEach(all.keys.sorted(), id: \.self) { currency in
                if let summary = all[currency] { details(s, summary, currency) }
            }
        }
    }
    func details(_ s: TravelState, _ summary: CurrencySummary, _ currency: String) -> some View {
        let groups = grouping == "日期" ? summary.days : (grouping == "城市" ? summary.cities : summary.categories)
        return VStack(alignment: .leading, spacing: 9) {
            Text(Money.show(summary.net, currency)).font(.headline)
            if grouping == "成员" {
                ForEach(summary.balance.keys.sorted(), id: \.self) { id in
                    HStack {
                        Text(s.name(id))
                        Spacer()
                        Text(
                            "已付 " + Money.plain(summary.paid[id] ?? 0, currency) + " · 承担 "
                                + Money.plain(summary.owed[id] ?? 0, currency))
                    }
                }
            } else {
                ForEach(groups.keys.sorted(), id: \.self) { key in
                    HStack {
                        Text(key)
                        Spacer()
                        Text(Money.plain(groups[key] ?? 0, currency)).monospacedDigit()
                    }
                }
            }
            if !summary.payments.isEmpty {
                Divider()
                Text("结算建议").font(.headline).foregroundStyle(.secondary)
                ForEach(summary.payments) { p in
                    HStack {
                        Text(s.name(p.from) + " → " + s.name(p.to))
                        Spacer()
                        Text(Money.plain(p.amount, currency)).bold()
                        Button("记录还款") { model.billDraft = BillDraft(payment: p, currency: currency) }
                    }
                }
            }
        }.padding(14).background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
    @ViewBuilder func transactions(_ s: TravelState) -> some View {
        let records = s.bills.filter { e in
            guard let b = e.bill, !onlyDay || e.day == model.dayID else { return false }
            let name = e.station.flatMap { s.stop($0)?.title } ?? ""
            let keywords = b.label + (b.leg?.title ?? name) + b.memo + s.name(b.payer)
            return query.isEmpty || keywords.localizedCaseInsensitiveContains(query)
        }
        Text("明细 · \(records.count) 笔").font(.headline)
        if records.isEmpty { Text(query.isEmpty ? "暂无消费" : "没有匹配的账单").foregroundStyle(.secondary) }
        ForEach(records.prefix(limit)) { event in
            if let bill = event.bill {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(bill.kind == .refund ? "退款 · " + bill.label : bill.label).font(.headline)
                        if let path = bill.leg { Text(path.title).font(.subheadline).foregroundStyle(.secondary) }
                        if !bill.memo.isEmpty { Text(verbatim: bill.memo) }
                        Text(
                            s.name(bill.payer) + " · \(bill.shares.count) 人 · "
                                + bill.time.formatted(date: .abbreviated, time: .shortened)
                        ).font(.caption)
                        if let id = event.station, let stop = s.stop(id) {
                            Text(stop.title).font(.caption)
                        }
                    }
                    Spacer()
                    Text(Money.show(bill.signed, bill.currency)).monospacedDigit()
                    Menu {
                        Button("编辑") {
                            if let day = event.day { model.dayID = day }
                            model.billDraft = BillDraft(stop: event.station, previous: event)
                        }
                        Button("移除", role: .destructive) { deletion = event }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }.fixedSize()
                }.padding(.vertical, 5)
                Divider()
            }
        }
        if records.count > limit { Button("加载更多") { limit += 60 } }
    }
}

private struct BudgetForm: View {
    @ObservedObject var model: TravelModel
    @State private var raw = ""
    @State private var rates = [String: String]()
    @State private var error = ""
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            if let state = model.state {
                let currency = state.plan.trip.baseCurrency
                Text("预算与汇率").font(.title2.bold())
                Text("总预算 · " + currency + "（留空即不限制）")
                TextField("0", text: $raw)
                Text("每 1 单位外币可兑换多少 " + currency + "？只用于总计和预算，结算仍按原币。")
                    .font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    ForEach(state.totals.keys.filter { $0 != currency }.sorted(), id: \.self) { c in
                        HStack {
                            Text(c)
                            TextField("手动汇率", text: Binding(get: { rates[c] ?? "" }, set: { rates[c] = $0 }))
                        }
                    }
                }
                Text(error).foregroundStyle(.red)
                HStack {
                    Button("取消") { dismiss() }
                    Spacer()
                    Button("保存") {
                        do {
                            let n = raw.isEmpty ? 0 : try Money.parse(raw, currency)
                            var values = [String: Decimal]()
                            for (c, input) in rates where !input.isEmpty {
                                try require(
                                    input.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
                                    "请输入有效的汇率")
                                guard let r = Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")) else {
                                    throw TripError("汇率无效")
                                }
                                values[c] = r
                            }
                            try model.store.budget(state, TripBudget(minor: n, currency: currency, rates: values))
                            try model.select(state.plan)
                            dismiss()
                        } catch { self.error = (error as? TripError)?.errorDescription ?? "保存失败" }
                    }.buttonStyle(.borderedProminent)
                }
            }
        }.textFieldStyle(.roundedBorder).padding(20).frame(width: 380, height: 400)
            .onAppear {
                if let b = model.state?.budget {
                    raw = b.minor == 0 ? "" : Money.plain(b.minor, b.currency)
                    rates = b.rates.mapValues { NSDecimalNumber(decimal: $0).stringValue }
                }
            }
    }
}
