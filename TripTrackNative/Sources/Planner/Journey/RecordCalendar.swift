import SwiftUI
import TripCore

struct RecordCalendar: View {
    @ObservedObject var model: TravelModel
    let state: TravelState
    let calendar: JourneyCalendar
    @State private var selected: String
    @State private var collapsed = false
    init(model: TravelModel, state: TravelState) {
        self.model = model
        self.state = state
        let calendar = JourneyCalendar(state)
        self.calendar = calendar
        _selected = State(initialValue: model.day?.date ?? calendar.days.keys.sorted().first ?? "")
    }
    var body: some View {
        let key =
            calendar.days[selected] != nil ? selected : (model.day?.date ?? calendar.days.keys.sorted().first ?? "")
        let month = String(key.prefix(7))
        #if os(macOS)
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 15) {
                    Text("旅行日历").font(.title2.bold())
                    VStack(spacing: 10) { monthGrid(month, key) }.buttonStyle(.plain).padding(14).panel(18)
                    HStack(spacing: 7) {
                        Circle().fill(.teal).frame(width: 6, height: 6)
                        Text("打卡与记录")
                        Circle().fill(.orange).frame(width: 6, height: 6).padding(.leading, 12)
                        Text("消费")
                    }.font(.subheadline).foregroundStyle(Color.slate).padding(.horizontal)
                    Spacer()
                }.frame(width: 350)
                ScrollView { LazyVStack(alignment: .leading, spacing: 12) { entries(key) }.padding(.bottom, 22) }
            }.padding(24)
        #else
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    monthGrid(month, key)
                    entries(key)
                }.padding(.horizontal, 17).padding(.bottom, 25)
            }
        #endif
    }
    @ViewBuilder private func monthGrid(_ month: String, _ key: String) -> some View {
        HStack {
            Button {
                shift(-1, month)
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .disabled(calendar.months.first == month).accessibilityLabel("上个月")
            Spacer()
            Button {
                withAnimation(.snappy) { collapsed.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(String(month.prefix(4)) + " 年 " + String(Int(month.suffix(2)) ?? 0) + " 月").font(
                        .headline
                    ).foregroundStyle(.primary)
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up").font(.caption)
                }
            }
            Spacer()
            Button {
                shift(1, month)
            } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(calendar.months.last == month).accessibilityLabel("下个月")
        }
        if !collapsed {
            grid(month, key)
        }
    }
    @ViewBuilder private func entries(_ key: String) -> some View {
        if let day = calendar.days[key] {
            #if os(iOS)
                Divider()
            #endif
            HStack {
                Text(
                    String(key.suffix(5)).replacingOccurrences(of: "-", with: "/") + "  "
                        + (day.travelDay?.city ?? "旅行记录")
                ).font(.headline)
                Spacer()
                if day.travelDay != nil {
                    Button("写记录") { model.noteDraft = NoteDraft(stop: nil) }
                    Button("记一笔") { model.billDraft = BillDraft() }
                }
            }.font(.subheadline.weight(.medium)).frame(minHeight: 38)
            let totals = day.totals
            if !totals.isEmpty {
                Text(totals.keys.sorted().map { Money.show(totals[$0]!, $0) }.joined(separator: "  ·  "))
                    .font(.title3.bold().monospacedDigit())
            }
            if day.events.isEmpty {
                Text("这一天还没有记录").foregroundStyle(.secondary).padding(.vertical, 10)
            }
            ForEach(day.events) { e in entry(e, day) }
        } else {
            Text("暂无记录").foregroundStyle(.secondary)
        }
    }
    #if os(macOS)
        private let cellBackground = Color.paper
        private let cellActive = Color(red: 0.46, green: 0.89, blue: 0.82)
    #else
        private let cellBackground = Color(uiColor: .secondarySystemBackground)
        private let cellActive = Color.mintBlue
    #endif
    private func grid(_ month: String, _ key: String) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 3) {
            ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) {
                Text($0).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(JourneyCalendar.cells(month).enumerated()), id: \.offset) { _, date in
                if date.isEmpty {
                    Color.clear.frame(height: 44)
                } else {
                    let day = calendar.days[date]
                    let active = date == key
                    Button {
                        select(date)
                    } label: {
                        VStack(spacing: 3) {
                            Text(String(Int(date.suffix(2)) ?? 0)).font(.body.weight(day != nil ? .semibold : .regular))
                                .foregroundStyle(
                                    active ? Color.black : day == nil ? Color.secondary.opacity(0.42) : Color.primary)
                            HStack(spacing: 3) {
                                if day?.hasNotes == true {
                                    Circle().fill(active ? Color.black : Color.teal).frame(width: 5, height: 5)
                                }
                                if day?.hasCosts == true {
                                    Circle().fill(active ? Color.black : Color.orange).frame(width: 5, height: 5)
                                }
                            }.frame(height: 5)
                        }.frame(width: 40, height: 40).background(active ? cellActive : Color.clear, in: Circle())
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(day == nil).accessibilityLabel(date + "，\(day?.events.count ?? 0) 条")
                }
            }
        }
    }
    private func entry(_ e: FieldEvent, _ day: JournalDay) -> some View {
        let place = e.station.flatMap { state.stop($0)?.title }
        let zone = TimeZone(identifier: day.travelDay?.timezone ?? state.plan.trip.timezone) ?? .current
        return HStack(alignment: .top, spacing: 10) {
            Text(e.recordedAt, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)).font(
                .caption.monospacedDigit()
            ).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                if let v = e.visit {
                    Label(
                        (place ?? v.original.title) + " · "
                            + (v.state == .skipped ? "已跳过" : v.state == .done ? "已完成" : "已到达"),
                        systemImage: v.state == .skipped ? "forward.end.circle" : "checkmark.circle"
                    )
                    .font(.subheadline.weight(.medium))
                }
                if let n = e.note {
                    HStack {
                        Text(place ?? (e.day == nil ? "整趟旅行" : "当天记录")).font(.headline)
                        Spacer()
                        Button("编辑") { model.noteDraft = NoteDraft(stop: e.station, existing: e) }.font(.subheadline)
                    }
                    if n.rating > 0 { Text(String(repeating: "★", count: n.rating)).foregroundStyle(.orange) }
                    if !n.text.isEmpty { Text(n.text) }
                    if !n.photos.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(n.photos) { p in PhotoTile(asset: p, model: model) } }
                        }
                    }
                }
                if let b = e.bill {
                    Button {
                        model.billDraft = BillDraft(stop: e.station, previous: e)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text((b.kind == .refund ? "退款 · " : "") + b.label)
                                Spacer()
                                Text(Money.show(b.signed, b.currency)).monospacedDigit()
                            }.font(.subheadline.bold())
                            if let whereTo = b.leg?.title ?? place {
                                Text(whereTo).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if !b.memo.isEmpty { Text(b.memo).font(.subheadline) }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(12).background(cellBackground, in: RoundedRectangle(cornerRadius: 16))
    }
    private func select(_ date: String) {
        guard let day = calendar.days[date] else { return }
        selected = date
        if let d = day.travelDay { model.dayID = d.id }
    }
    private func shift(_ offset: Int, _ month: String) {
        guard let current = calendar.months.firstIndex(of: month), calendar.months.indices.contains(current + offset)
        else { return }
        let dest = calendar.months[current + offset]
        if let date = calendar.days.keys.filter({ $0.hasPrefix(dest) }).min() { select(date) }
    }
}
