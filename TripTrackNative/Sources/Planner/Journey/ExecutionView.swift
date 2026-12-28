import MapKit
import SwiftUI
import TripCore

struct DayChooser: View {
    @ObservedObject var model: TravelModel
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.state?.plan.days ?? []) { d in
                        Button {
                            model.dayID = d.id
                            model.completion = nil
                            model.toast = nil
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(d.date.suffix(5)).replacingOccurrences(of: "-", with: "/")).font(
                                    .caption.bold())
                                Text(d.city).font(.callout).lineLimit(1)
                            }.frame(minWidth: 78, alignment: .leading).padding(10)
                                .background(
                                    model.dayID == d.id ? Color.teal : Color.secondary.opacity(0.09),
                                    in: RoundedRectangle(cornerRadius: 14)
                                )
                                .foregroundStyle(model.dayID == d.id ? Color.white : Color.primary)
                        }.buttonStyle(.plain).id(d.id)
                    }
                }.padding(.horizontal)
            }.onChange(of: model.dayID, initial: true) { _, id in reader.scrollTo(id, anchor: .center) }
        }
    }
}

#if os(macOS)
    struct ExecutionView: View {
        @ObservedObject var model: TravelModel
        @State private var showMap = false
        @State private var restore: FieldStop?
        @State private var skip: FieldStop?
        @State private var reason = ""
        @State private var replace: FieldStop?
        @State private var adding = false
        var body: some View {
            VStack(spacing: 8) {
                HStack {
                    Text("实际行程").font(.title2.bold())
                    Spacer()
                    if !model.rows.isEmpty {
                        Button(showMap ? "收起地图" : "地图", systemImage: "map") { showMap.toggle() }
                    }
                    Button("添加途经点", systemImage: "plus") { adding = true }.buttonStyle(Primary()).disabled(
                        model.day == nil)
                }.padding(.horizontal, 20).padding(.top, 10)
                DayChooser(model: model)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if showMap { DayOverview(rows: model.rows).id(model.dayID) }
                        if model.rows.isEmpty {
                            Text(model.day == nil ? "请先设置旅行日期" : "当天暂无行程").foregroundStyle(.secondary)
                        }
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { i, s in
                            card(s, i)
                        }
                    }.padding()
                }
            }
            .alert(
                "跳过这一站", isPresented: Binding(get: { skip != nil }, set: { if !$0 { skip = nil } }), presenting: skip
            ) {
                s in
                TextField("原因（可选）", text: $reason)
                Button("确定跳过") { model.mark(s, .skipped, reason: reason) }
                Button("取消", role: .cancel) {}
            }
            .alert(
                "恢复到未完成？", isPresented: Binding(get: { restore != nil }, set: { if !$0 { restore = nil } }),
                presenting: restore
            ) { item in
                Button("取消", role: .cancel) {}
                Button("确认恢复") { model.mark(item, nil) }
            } message: { item in
                Text("「" + item.title + "」将恢复到未完成。")
            }
            .sheet(item: $replace) { item in
                PlaceChoice(model: model, replacing: item)
            }
            .sheet(isPresented: $adding) { PlaceChoice(model: model) }
        }
        private func card(_ s: FieldStop, _ index: Int) -> some View {
            let visit = model.state?.visit(s.id)
            let isNext = model.next?.id == s.id
            let costs = model.state?.bills.filter { $0.station == s.id } ?? []
            return HStack(alignment: .top, spacing: 16) {
                if let visit, visit.state == .done {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(Color.lagoon)
                        .frame(width: 34, height: 34)
                } else {
                    Text("\(index+1)").font(.headline.monospacedDigit()).foregroundStyle(
                        isNext ? Color.white : Color.slate
                    )
                    .frame(width: 32, height: 32).background(isNext ? Color.solidTeal : Color.linen, in: Circle())
                }
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 10) {
                        Text(s.title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                        if isNext { Text("下一站").pill() }
                        if let m = s.fixed {
                            Label(Dates.clock(m), systemImage: "lock").font(.callout).foregroundStyle(Color.ember)
                        }
                    }
                    if let prev = model.state?.original(s.id), prev.title != s.title {
                        Text("原计划 · " + prev.title).foregroundStyle(Color.slate)
                    }
                    if let visit {
                        HStack(spacing: 12) {
                            Text(visit.state == .done ? "已完成" : visit.state == .arrived ? "已到达" : "已跳过")
                                .foregroundStyle(Color.lagoon)
                            if let a = visit.arrival { Text("到达 " + clock(a)) }
                            if let d = visit.departure { Text("离开 " + clock(d)) }
                            if !visit.reason.isEmpty { Text(visit.reason) }
                        }.font(.callout.monospacedDigit()).foregroundStyle(Color.slate)
                    } else {
                        Text(s.label).foregroundStyle(Color.slate)
                    }
                    if !s.address.isEmpty { Text(s.address).foregroundStyle(Color.slate) }
                    if !s.memo.isEmpty { Text(s.memo) }
                    if !costs.isEmpty {
                        DisclosureGroup("消费 \(costs.count) 笔") {
                            ForEach(costs) { e in
                                if let b = e.bill {
                                    Button(b.category + " · " + Money.show(b.signed, b.currency)) {
                                        model.billDraft = BillDraft(stop: s.id, previous: e)
                                    }
                                    .buttonStyle(.plain).foregroundStyle(Color.lagoon)
                                }
                            }
                        }.fixedSize(horizontal: true, vertical: false)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 13) {
                    HStack(spacing: 9) {
                        if visit == nil || visit?.state == .arrived {
                            Button("完成") { model.mark(s, .done) }.buttonStyle(Primary())
                        } else {
                            Button("恢复") { restore = s }
                        }
                        Menu {
                            if visit == nil {
                                Button("到达") { model.mark(s, .arrived) }
                                Button("跳过") {
                                    reason = ""
                                    skip = s
                                }
                            }
                            Button("记账", systemImage: "creditcard") { model.billDraft = BillDraft(stop: s.id) }
                            Divider()
                            Button("上移") { move(s, -1) }.disabled(index == 0)
                            Button("下移") { move(s, 1) }.disabled(index + 1 == model.rows.count)
                            Button("替换途经点") { replace = s }.disabled(visit != nil)
                            if case .replacement = model.state?.current("replace/" + s.id) {
                                Button("恢复原地点") { clear("replace/", s) }.disabled(visit != nil)
                            }
                            if case .position = model.state?.current("order/" + s.id) {
                                Button("恢复顺序") { clear("order/", s) }
                            }
                            if s.planned == nil && visit == nil { Button("撤销添加") { clear("add/", s) } }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.title3)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
                    }
                    HStack(spacing: 16) {
                        Button("写记录", systemImage: "square.and.pencil") { model.noteDraft = NoteDraft(stop: s.id) }
                    }.buttonStyle(.plain).foregroundStyle(Color.lagoon)
                }.fixedSize()
            }.padding(18).panel(16).overlay(
                RoundedRectangle(cornerRadius: 16).stroke(isNext ? Color.lagoon.opacity(0.4) : .clear, lineWidth: 1))
        }
        func clock(_ d: Date) -> String {
            let f = DateFormatter()
            f.timeZone = TimeZone(identifier: model.day?.timezone ?? "")
            f.dateFormat = "HH:mm"
            return f.string(from: d)
        }
        func move(_ s: FieldStop, _ n: Int) {
            if let state = model.state { model.action { try model.store.shift(state, s, by: n) } }
        }
        func clear(_ prefix: String, _ s: FieldStop) {
            if let state = model.state {
                model.action {
                    try model.store.save(state, key: prefix + s.id, value: .removed, day: s.day, station: s.id)
                }
            }
        }
    }

#endif
struct PlaceChoice: View {
    @ObservedObject var model: TravelModel
    var replacing: FieldStop? = nil
    var embedded = false
    var insertAfter: String? = nil
    var startFirst = false
    @State private var collect = false
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    @State private var after = ""
    @FocusState private var focus: Bool
    private func submitName() {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = model.favorites.filter { $0.name == name }
        if !name.isEmpty && matches.count < 2 { add(matches.first) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !embedded {
                HStack {
                    Text(replacing == nil ? "添加途经点" : "替换途经点").font(.title2.bold())
                    Spacer()
                    Button("关闭") { dismiss() }
                }
            }
            #if os(iOS)
                if embedded {
                    HStack {
                        Text("想去").font(.title2.bold())
                        Spacer()
                        Button("收藏地点", systemImage: "bookmark") { collect = true }
                    }.sheet(isPresented: $collect) { SaveFavorite(model: model) }
                }
            #endif
            TextField(replacing == nil ? "输入地名或搜索收藏" : "搜索收藏", text: $query)
                .textFieldStyle(.roundedBorder).focused($focus)
                .onSubmit { if replacing == nil && !query.isEmpty { submitName() } }
            if replacing == nil {
                OrderPicker(
                    model: model, day: model.dayID, after: after.isEmpty || after == "first" ? nil : after,
                    first: after == "first", success: { if !embedded { dismiss() } })
                Picker("位置", selection: $after) {
                    Text("当日开头").tag("first")
                    Text("当日末尾").tag("")
                    ForEach(model.rows) { s in Text(s.title + " 之后").tag(s.id) }
                }
                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if model.favorites.filter({
                        $0.name == query.trimmingCharacters(in: .whitespacesAndNewlines)
                    }).count < 2 {
                        Button("添加「" + query + "」") { submitName() }.buttonStyle(.borderedProminent)
                    } else {
                        Text("请选择同名地点").font(.caption)
                    }
                }
            }
            let places = model.favorites.filter {
                query.isEmpty || ($0.name + $0.city + $0.category).localizedCaseInsensitiveContains(query)
            }
            if places.isEmpty { Text(query.isEmpty ? "暂无收藏" : "收藏中无匹配地点").foregroundStyle(.secondary) }
            List(places) { p in
                HStack {
                    VStack(alignment: .leading) {
                        Text(p.name).bold()
                        Text(p.city + " · " + p.category).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(replacing == nil ? "加入当天" : "替换") { add(p) }.buttonStyle(.bordered)
                }
            }.listStyle(.plain)
            if let error = model.error { Text(error).foregroundStyle(.red).font(.caption) }
        }.padding().frame(minWidth: 300, minHeight: 320)
            .onAppear {
                if !embedded {
                    after = startFirst ? "first" : insertAfter ?? ""
                    focus = true
                }
            }
            #if os(macOS)
                .frame(width: 435, height: 430)
            #endif
    }
    func add(_ p: Place?) {
        guard let state = model.state, model.day != nil else { return }
        let ok = model.action("已更新当天行程") {
            if let replacing, let p {
                try model.store.replace(state, replacing, with: p)
            } else {
                try model.store.add(
                    state, day: model.dayID, title: p?.name ?? query, place: p,
                    after: after.isEmpty || after == "first" ? nil : after, first: after == "first")
            }
        }
        if ok {
            query = ""
            after = ""
            if !embedded { dismiss() }
        }
    }
}

struct DayOverview: View {
    let rows: [FieldStop]
    var body: some View {
        VStack(alignment: .leading) {
            let mapPins = rows.filter { $0.point != nil && $0.point?.system != "GCJ02" }
            if !mapPins.isEmpty {
                Map {
                    ForEach(mapPins) { s in
                        if let p = s.point {
                            Marker(
                                s.title,
                                coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))
                        }
                    }
                }.frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            if rows.contains(where: { $0.point?.system == "GCJ02" }) {
                Text("高德地点请在高德地图查看").font(.caption).foregroundStyle(.secondary)
                ForEach(rows.filter { $0.point?.system == "GCJ02" }) { s in
                    if let p = s.point, let u = Navigation.amapWeb(to: p, name: s.title, mode: .walk) {
                        Link(s.title, destination: u)
                    }
                }
            }
            if rows.allSatisfy({ $0.point == nil }) { Text("请在行程规划中定位").font(.caption) }
        }
    }
}
#if os(iOS)
    struct DirectionSheet: View {
        @ObservedObject var model: TravelModel
        let item: FieldStop
        @State private var previous = false
        @State private var mode: Mode = .walk
        @State private var error = ""
        var origin: FieldStop? {
            guard let i = model.rows.firstIndex(where: { $0.id == item.id }), i > 0 else { return nil }
            return model.rows[i - 1]
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                Text("导航至 " + item.title).font(.title2.bold())
                if let origin { Toggle("从「" + origin.title + "」出发", isOn: $previous) }
                if !previous { Label("我的位置", systemImage: "location") }
                Picker("交通", selection: $mode) { ForEach(Mode.allCases) { m in Text(m.title).tag(m) } }.pickerStyle(
                    .segmented)
                if let end = item.point, !previous || origin?.point != nil {
                    let paths = Navigation.directions(
                        to: end, name: item.title, from: previous ? origin?.point : nil, startName: origin?.title ?? "",
                        mode: mode)
                    if paths.isEmpty {
                        Text("坐标来源不同，请改用当前位置或先核实地点。")
                    } else {
                        Button(end.system == "MapKit" ? "打开 Apple 地图" : "打开高德地图") { launch(paths) }.buttonStyle(
                            .borderedProminent)
                        if end.system == "WGS84", let last = paths.last { Button("Apple 地图") { launch([last]) } }
                    }
                } else {
                    Text("地点尚未定位，无法直接导航。")
                }
                if let url = Navigation.search((model.day?.city ?? "") + " " + item.title) {
                    Link("在高德查找地点", destination: url)
                }
                Text(error).foregroundStyle(.red)
            }.padding(22).presentationDetents([.medium, .large]).onAppear { mode = item.mode }
        }
        func launch(_ urls: [URL]) {
            Task { @MainActor in
                for u in urls {
                    if u.scheme == "iosamap" && !UIApplication.shared.canOpenURL(u) { continue }
                    if await UIApplication.shared.open(u) { return }
                }
                error = "地图应用未响应，请重新核实地点。"
            }
        }
    }
#endif
