import SwiftUI
import TripCore

struct FieldPreview: View {
    @ObservedObject var plan: Planner
    var body: some View {
        HStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 18) {
                Text("随身预览").font(.system(size: 24, weight: .bold))
                Text("用今天的顺序走一遍。\n此处的打卡与消费只在预览内保留，离开页面即清空。").lineSpacing(5).foregroundStyle(Color.slate)
                Picker("日期", selection: Binding(get: { plan.dayID }, set: { d in plan.perform { plan.dayID = d } })) {
                    ForEach(plan.days) { d in Text(d.date + " " + d.city).tag(d.id) }
                }.disabled(plan.days.isEmpty)
                Text("导航会展示可用方式，预览不调用其他 App。消费按人民币演示。").font(.caption).foregroundStyle(Color.slate)
            }.frame(width: 240)
            PhoneSurface(
                title: plan.day?.city ?? "今日", date: plan.day?.date ?? "",
                original: plan.stops.compactMap { plan.place($0.placeId) }, library: plan.places,
                stops: plan.stops, start: plan.day?.startMinute ?? 540
            )
            .frame(width: 390).frame(maxHeight: 780).background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 32)).overlay(
                RoundedRectangle(cornerRadius: 32).stroke(Color.ink, lineWidth: 6)
            )
            .shadow(color: .black.opacity(0.10), radius: 12, y: 6).padding(.vertical, 20)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PhoneSurface: View {
    let title, date: String
    let original, library: [Place]
    let stops: [Stop]
    let start: Int
    @State var day: FieldDay
    @State private var tab = "行程"
    @State private var tool = ""
    @State private var current: String?
    @State private var fromPrevious = false
    @State private var amount = ""
    @State private var people = 1
    @State private var comment = ""
    @State private var warning = ""
    @State private var extra = ""
    @State private var justDone: String?
    @State private var extraNames = [String: String]()
    init(title: String, date: String, original: [Place], library: [Place], stops: [Stop], start: Int = 540) {
        self.stops = stops
        self.start = start
        self.title = title
        self.date = date
        self.original = original
        self.library = library
        _day = State(initialValue: FieldDay(original.enumerated().map { "\($0.offset)/\($0.element.id)" }))
    }
    func place(_ key: String?) -> Place? {
        guard let key else { return nil }
        return library.first { key.hasSuffix("/" + $0.id) }
    }
    func planned(_ key: String) -> Stop? {
        guard let first = key.split(separator: "/").first, let index = Int(first), stops.indices.contains(index) else {
            return nil
        }
        return stops[index]
    }
    var next: String? { day.order.first { day.states[$0] == nil } }
    func details(_ key: String) -> String {
        guard let item = planned(key) else { return "临时加入" }
        let title = place(key)?.category ?? ""
        return "\(title)  ·  停留 \(item.plannedDuration) 分钟"
    }
    func name(_ key: String?) -> String { place(key)?.name ?? key.flatMap { extraNames[$0] } ?? "独立记录" }
    func open(_ kind: String, _ key: String? = nil) {
        current = key
        amount = ""
        people = 1
        comment = key.flatMap { day.comments[$0] } ?? ""
        warning = ""
        extra = ""
        fromPrevious = false
        tool = kind
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(date).font(.callout).foregroundStyle(Color.slate)
                HStack {
                    Text(tab == "行程" ? title : tab).font(.title.bold())
                    Spacer()
                    if tab == "行程" {
                        Text("\(day.states.values.filter{$0 == .done}.count) / \(day.order.count)").pill()
                    }
                }
            }.padding(.horizontal, 21).padding(.vertical, 19)
            ScrollView {
                VStack(spacing: 10) {
                    if tab == "想去" {
                        ForEach(library) { p in
                            HStack {
                                Text(p.name)
                                Spacer()
                                Button("加入今日") {
                                    day.order.append(UUID().uuidString + "/" + p.id)
                                    tab = "行程"
                                }
                            }
                            .padding(12).panel()
                        }
                    } else if tab == "账本" {
                        Text(money(day.expenses.reduce(0) { $0 + $1.minor })).font(.largeTitle.bold()).frame(
                            maxWidth: .infinity, alignment: .leading)
                        Button("记一笔") { open("记账") }.buttonStyle(Primary())
                        ForEach(day.expenses) { e in
                            VStack(alignment: .leading) {
                                HStack {
                                    Text(name(e.place))
                                    Spacer()
                                    Text(money(e.minor)).bold()
                                }
                                if e.people > 1 {
                                    Text("分摊  " + e.shares.map(money).joined(separator: " / ")).font(.caption)
                                }
                            }.padding().panel()
                        }
                    } else if tab == "记录" {
                        ForEach(day.order, id: \.self) { key in
                            Button {
                                open("简评", key)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(name(key)).bold()
                                        Text(day.comments[key] ?? "写下简评").foregroundStyle(Color.slate)
                                    }
                                    Spacer()
                                    Text("\(day.expenses.filter{$0.place==key}.count) 笔").pill()
                                }.padding().panel()
                            }.buttonStyle(.plain)
                        }
                    } else {
                        if day.order.isEmpty { EmptyPanel(icon: "sun.max", title: "当天暂无行程", hint: "点 + 添加途经点") }
                        if !day.order.isEmpty {
                            HStack(spacing: 9) {
                                Image(systemName: next == nil ? "checkmark.seal" : "location.fill")
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(next == nil ? "今天的安排已处理" : ("下一站 · " + name(next))).font(.headline)
                                    Text(
                                        next == day.order.first
                                            ? "计划 " + Dates.clock(start) + " 出发"
                                            : "剩余 \(day.order.filter{day.states[$0]==nil}.count) 站"
                                    ).font(.caption).opacity(0.86)
                                }
                                Spacer()
                                Button("记一笔") { open("记账") }.buttonStyle(.plain).padding(.horizontal, 11)
                                    .frame(height: 35).background(
                                        .white.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                            }.padding(14).foregroundStyle(.white).background(
                                Color.lagoon, in: RoundedRectangle(cornerRadius: 15))
                        }
                        ForEach(Array(day.order.enumerated()), id: \.element) { i, key in
                            if i > 0 {
                                let item = planned(key)
                                let manual =
                                    item?.manualFrom == planned(day.order[i - 1])?.id ? item?.manualMinutes : nil
                                HStack {
                                    Image(systemName: item?.transport.icon ?? "arrow.down")
                                    Text(item?.transport.title ?? "前往下一站")
                                    Text(manual.map { "约 \($0) 分钟" } ?? "路程待核对")
                                    Spacer()
                                }.font(.caption).foregroundStyle(Color.slate).padding(.leading, 19)
                            }
                            stop(i, key)
                        }
                    }
                }.padding(14)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.linen)
            if let key = justDone {
                HStack {
                    Text("已打卡").fontWeight(.medium)
                    Spacer()
                    Button("记一笔") { open("记账", key) }
                    Button("写简评") { open("简评", key) }
                    Button {
                        justDone = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                }.buttonStyle(.plain).padding(13).background(Color.tide)
            }
            HStack(spacing: 2) {
                ForEach(["行程", "想去", "＋", "记录", "账本"], id: \.self) { label in
                    Button {
                        if label == "＋" {
                            open("快捷操作")
                        } else {
                            tab = label
                            justDone = nil
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(
                                systemName: [
                                    "行程": "map", "想去": "bookmark", "＋": "plus.circle.fill", "记录": "book",
                                    "账本": "wallet.pass",
                                ][label]!
                            )
                            .font(.system(size: label == "＋" ? 33 : 19))
                            if label != "＋" { Text(label).font(.caption) }
                        }.foregroundStyle(tab == label || label == "＋" ? Color.lagoon : Color.slate).frame(
                            maxWidth: .infinity, minHeight: 50
                        ).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.vertical, 9)
        }.background(.white).foregroundStyle(Color.ink).tint(Color.lagoon).overlay(alignment: .bottom) {
            if !tool.isEmpty {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.21).onTapGesture { tool = "" }
                    sheet.padding(19).background(.white, in: RoundedRectangle(cornerRadius: 22))
                }
            }
        }
    }
    func money(_ n: Int) -> String { String(format: "¥%.2f", Double(n) / 100) }
    func stop(_ i: Int, _ key: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(i+1)").pill()
                Text(name(key)).font(.headline).lineLimit(1)
                Spacer()
                if let v = day.states[key] {
                    Text(v.rawValue).pill()
                } else if let t = planned(key)?.fixedMinute {
                    Text(Dates.clock(t)).pill(.ember)
                }
                Menu {
                    Button("上移") { day.order.swapAt(i, i - 1) }.disabled(i == 0)
                    Button("下移") { day.order.swapAt(i, i + 1) }.disabled(i + 1 >= day.order.count)
                    Button("替换途经点") { open("替换途经点", key) }
                    Button("记账") { open("记账", key) }
                    Button("撤销状态") {
                        day.states[key] = nil
                        justDone = nil
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }.menuStyle(.borderlessButton).fixedSize()
            }
            Text(details(key)).font(.callout).foregroundStyle(Color.slate)
            HStack {
                Button {
                    open("导航", key)
                } label: {
                    Label("导航", systemImage: "location.north.fill")
                }.buttonStyle(Primary())
                Spacer()
                Button("跳过") {
                    day.states[key] = .skipped
                    justDone = nil
                }.buttonStyle(.plain).frame(minWidth: 50, minHeight: 44).foregroundStyle(Color.slate)
                Button("完成") {
                    day.states[key] = .done
                    justDone = key
                }.buttonStyle(.plain).frame(minWidth: 50, minHeight: 44).foregroundStyle(Color.lagoon).fontWeight(
                    .semibold)
            }
        }.padding(12).panel()
    }
    @ViewBuilder var sheet: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(tool).font(.title3.bold())
                Spacer()
                Button("关闭") { tool = "" }
            }
            if tool == "快捷操作" {
                HStack {
                    Button("记账") { open("记账") }.buttonStyle(Primary())
                    Button("添加途经点") { open("添加途经点") }
                    Button("写简评") { open("简评", day.order.first) }.disabled(day.order.isEmpty)
                }
            } else if tool == "导航" {
                let i = day.order.firstIndex(of: current ?? "") ?? 0
                Text((fromPrevious && i > 0 ? name(day.order[i - 1]) : "当前位置") + " → " + name(current)).bold()
                Toggle("按上一站出发", isOn: $fromPrevious).disabled(i == 0)
                if let p = place(current)?.point {
                    let start = fromPrevious && i > 0 ? place(day.order[i - 1])?.point : nil
                    let ok = !fromPrevious || start != nil
                    Text(
                        ok && Navigation.amap(to: p, name: name(current), from: start, mode: .walk) != nil
                            ? "高德地图 · 可跳转" : "高德需先核对坐标")
                    Text(
                        ok && Navigation.apple(to: p, from: start, mode: .walk) != nil
                            ? "Apple 地图 · 可跳转" : "Apple 地图需先核对坐标")
                } else {
                    Text("地点尚未定位，先在规划中心核对。")
                }
            } else if tool == "记账" {
                Text(name(current))
                TextField("金额", text: $amount).font(.title).textFieldStyle(.roundedBorder)
                Stepper("\(people) 人均分", value: $people, in: 1...12)
                Button("保存") {
                    do {
                        try day.record(amount, place: current, people: people)
                        tool = ""
                        justDone = nil
                        tab = "账本"
                    } catch { warning = error.localizedDescription }
                }.buttonStyle(Primary())
            } else if tool == "简评", let current {
                Text(name(current))
                TextField("最想记下什么？", text: $comment, axis: .vertical).lineLimit(3...5).textFieldStyle(.roundedBorder)
                Text("照片由真机选取，预览不访问相册").foregroundStyle(Color.slate).font(.caption)
                Button("保存简评") {
                    day.comments[current] = comment
                    tool = ""
                    justDone = nil
                }.buttonStyle(Primary())
            } else {
                TextField("地点名称", text: $extra).textFieldStyle(.roundedBorder)
                Button("确定") {
                    let id = UUID().uuidString
                    extraNames[id] = extra
                    if let key = current, let i = day.order.firstIndex(of: key) {
                        day.order[i] = id
                    } else {
                        day.order.append(id)
                    }
                    tab = "行程"
                    tool = ""
                }.buttonStyle(Primary()).disabled(extra.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !warning.isEmpty { Text(warning).foregroundStyle(Color.ember) }
        }
    }
}
