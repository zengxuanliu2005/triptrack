import SwiftUI
import TripCore

struct DailyView: View {
    @ObservedObject var plan: Planner
    @ObservedObject var atlas: Atlas
    var offlinePreview: Bool
    @State private var deletion: Stop?
    @State private var target: Place?
    @State private var topDrop = ""
    @State private var bill: BillDraft?
    @State private var note: NoteDraft?
    @State private var editClock = false
    @State private var startMinute = 540

    var pins: [Pin] {
        plan.stops.enumerated().compactMap { i, item in
            guard let p = plan.place(item.placeId), let point = p.point, atlas.compatible(point) else { return nil }
            return Pin(id: item.id, number: i + 1, title: p.name, point: point)
        }
    }
    var snapshot: [String] {
        [plan.dayID, plan.day?.city ?? ""]
            + plan.stops.map { "\($0.id)\($0.transport.rawValue)\($0.placeId)\($0.manualMinutes ?? -1)" }
            + pins.map { "\($0.id)\($0.point)" }
    }
    var slots: [Slot] {
        schedule(plan.stops, start: plan.day?.startMinute ?? 540, routes: atlas.estimates.mapValues(\.leg))
    }
    var city: String { plan.day?.city ?? plan.cities.first?.name ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            if plan.days.isEmpty {
                Spacer()
                EmptyPanel(icon: "calendar.badge.plus", title: "日期待定", hint: "设置日期后即可安排行程。")
                HStack {
                    Button("查看收藏") { plan.section = .favorites }
                    Button("设置日期") { plan.editingTrip = true }.buttonStyle(Primary())
                }
                Spacer()
            } else {
                daysBar
                Divider()
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            heading
                            PlacePicker(plan: plan, atlas: atlas, tripCity: city, addToDay: true, locating: $target)
                                .padding(.horizontal, 18).padding(.bottom, 10)
                            ScrollViewReader { proxy in
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 0) {
                                        if !slots.isEmpty { edge(first: true) }
                                        ForEach(Array(slots.enumerated()), id: \.element.id) { i, slot in
                                            VStack(spacing: 0) {
                                                if i > 0 { segment(i, slot) }
                                                card(i, slot)
                                            }.id(slot.id)
                                                .overlay(alignment: .top) {
                                                    if topDrop == slot.id {
                                                        Capsule().fill(Color.lagoon).frame(height: 3)
                                                    }
                                                }
                                                .dropDestination(for: String.self) { values, _ in
                                                    plan.drop(values, day: plan.dayID, before: slot.id)
                                                } isTargeted: { value in
                                                    topDrop = value ? slot.id : ""
                                                }
                                        }
                                        edge(first: false)
                                            .frame(maxWidth: .infinity).background(
                                                topDrop == "end" ? Color.tide : .clear
                                            )
                                            .contentShape(Rectangle())
                                            .dropDestination(for: String.self) { values, _ in
                                                plan.drop(values, day: plan.dayID, before: nil)
                                            } isTargeted: { v in
                                                topDrop = v ? "end" : ""
                                            }
                                    }.padding(.horizontal, 18).padding(.vertical, 5)
                                }.onChange(of: plan.selected) { _, id in
                                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                                }
                            }
                        }.frame(width: min(500, max(366, geo.size.width * 0.402))).background(Color.paper)
                        Divider()
                        if offlinePreview {
                            OfflineSummary(plan: plan)
                        } else {
                            AtlasView(plan: plan, atlas: atlas, pins: pins)
                                .overlay(alignment: .topLeading) { selectionPanel }

                        }
                    }
                }
            }
        }
        .onAppear { atlas.gaode?.select = { [weak plan] id in plan?.selected = id } }
        .task(id: snapshot) {
            guard !offlinePreview else { return }
            atlas.resetRoute()
            try? await Task.sleep(nanoseconds: 180_000_000)
            if !Task.isCancelled { await atlas.route(plan.stops, places: plan.places, city: city) }
        }
        .sheet(item: $bill) { d in if let live = plan.live { BillForm(model: live, draft: d) } }
        .sheet(item: $note) { d in if let live = plan.live { NoteForm(model: live, draft: d) } }
        .onDisappear { atlas.resetRoute() }
        .confirmationDialog(
            "从当天行程移除？收藏和已有记录会保留。", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
            presenting: deletion
        ) { item in
            Button("移除这一站", role: .destructive) { plan.perform("已从行程移除") { try plan.store.remove(item) } }
            Button("取消", role: .cancel) {}
        }
    }

    var daysBar: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(plan.days) { d in
                        let selected = d.id == plan.dayID
                        Button {
                            plan.showDay(d.id)
                        } label: {
                            HStack(spacing: 7) {
                                Text(String(d.date.suffix(5)).replacingOccurrences(of: "-", with: "/")).font(
                                    .system(size: 13, weight: .semibold, design: .rounded))
                                Text(d.city).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            }.padding(.horizontal, 13).frame(height: 34)
                                .foregroundStyle(selected ? Color.white : Color.slate)
                                .background(
                                    selected ? Color.solidTeal : Color.clear, in: RoundedRectangle(cornerRadius: 10)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10).stroke(
                                        topDrop == d.id ? Color.lagoon : .clear, lineWidth: 2)
                                )
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).id(d.id)
                            .dropDestination(for: String.self) { payload, _ in
                                plan.drop(payload, day: d.id, before: nil)
                            } isTargeted: { value in
                                topDrop = value ? d.id : ""
                            }
                    }
                }.padding(.horizontal, 15).padding(.vertical, 9)
            }.background(Color.paper).onChange(of: plan.dayID, initial: true) { _, id in reader.scrollTo(id) }
        }
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Button {
                startMinute = plan.day?.startMinute ?? 540
                editClock = true
            } label: {
                Label(Dates.clock(plan.day?.startMinute ?? 540) + " 出发", systemImage: "clock")
                    .font(.system(size: 14, weight: .semibold))
            }.buttonStyle(.plain).help("调整出发时间")
                .popover(isPresented: $editClock) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("出发时间").font(.headline)
                        ClockPicker(minute: $startMinute)
                        HStack {
                            Button("取消") { editClock = false }
                            Spacer()
                            Button("保存") {
                                if let d = plan.day,
                                    plan.perform("已更新出发时间", { try plan.store.start(d, minute: startMinute) })
                                {
                                    editClock = false
                                }
                            }.buttonStyle(Primary())
                        }
                    }.padding(17)
                }
            if !slots.isEmpty { Text("\(slots.count) 站").font(.callout).foregroundStyle(Color.slate) }
            Spacer()
            if let live = plan.live, let state = live.state, !state.suggestions(plan.dayID).isEmpty {
                OrderPicker(model: live, day: plan.dayID, plan: plan).menuStyle(.borderlessButton).fixedSize()
            }
            Button {
                Task { await atlas.route(plan.stops, places: plan.places, city: city, force: true) }
            } label: {
                Image(systemName: "arrow.clockwise").frame(width: 23, height: 26)
            }.buttonStyle(.plain).help("重新计算路线").disabled(plan.stops.count < 2 || atlas.busy)
        }.padding(.horizontal, 20).padding(.vertical, 11)
    }

    private func insert(before: String?) {
        plan.insertion = Planner.Insertion(before: before)
    }
    private func edge(first: Bool) -> some View {
        Button {
            insert(before: first ? plan.stops.first?.id : nil)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                Text("添加")
            }.font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 31)
                .foregroundStyle(Color.lagoon).background(Color.linen, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.vertical, 7).help(first ? "在第一站前添加" : "在末站后添加")
    }
    private func segment(_ index: Int, _ slot: Slot) -> some View {
        let stop = slot.stop
        let prev = plan.stops[index - 1]
        let bound = stop.bookedFrom(prev)
        return HStack(spacing: 9) {
            ZStack {
                Path { line in
                    line.move(to: CGPoint(x: 15, y: 0))
                    line.addLine(to: CGPoint(x: 15, y: 48))
                }
                .stroke(Color.slate.opacity(0.48), style: StrokeStyle(lineWidth: 1.4, dash: [3, 3]))
                Menu {
                    Button("插入经停点", systemImage: "mappin.and.ellipse") { insert(before: stop.id) }
                    if let state = plan.live?.state, let a = state.stop(prev.id), let b = state.stop(stop.id),
                        state.legs(plan.dayID).contains(FareLeg(a, b))
                    {
                        Button("记账", systemImage: "creditcard") { bill = BillDraft(leg: FareLeg(a, b)) }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.lagoon)
                        .frame(width: 19, height: 19).background(Color.paper, in: Circle()).overlay(
                            Circle().stroke(Color.lagoon.opacity(0.4)))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.frame(width: 30, height: 48)
            if bound {
                Label(
                    plan.live?.state?.reservations.first { $0.id == stop.bookingId }?.name ?? "预订",
                    systemImage: "ticket")
            } else {
                Menu {
                    ForEach(Mode.allCases) { m in
                        Button(m.title, systemImage: m.icon) {
                            plan.perform {
                                try plan.store.edit(
                                    stop, duration: stop.plannedDuration, fixed: stop.fixedMinute, mode: m, manual: nil,
                                    previous: prev.id, note: stop.note)
                            }
                        }
                    }
                    Divider()
                    Button("手填用时") { plan.editItem = stop }
                    if let a = plan.place(prev.placeId), let b = plan.place(stop.placeId) {
                        let link = b.point.flatMap {
                            Navigation.amapWeb(
                                to: $0, name: b.name, from: a.point, startName: a.name, mode: stop.transport)
                        }
                        if let url = link ?? Navigation.search(b.city + " " + b.name) {
                            Link(link == nil ? "在高德查找" : "高德查看路线", destination: url)
                        }
                    }
                } label: {
                    Label(stop.transport.title, systemImage: stop.transport.icon)
                }
                .menuStyle(.borderlessButton).fixedSize()
                if let leg = slot.inbound {
                    Text("\(leg.minutes) 分钟").monospacedDigit()
                    if let length = leg.meters {
                        Text(length < 1000 ? "\(length) m" : String(format: "%.1f km", Double(length) / 1000))
                    } else {
                        Text("手填")
                    }
                } else {
                    Text(atlas.busy ? "测算中" : "待测算")
                }
                Spacer()
                Button("详情") { plan.editItem = stop }.buttonStyle(.plain).foregroundStyle(Color.lagoon)
            }
        }.font(.callout).foregroundStyle(Color.slate).padding(.horizontal, 12)
    }
    private func card(_ i: Int, _ slot: Slot) -> some View {
        let item = slot.stop
        let p = plan.place(item.placeId)
        let active = plan.selected == item.id
        return HStack(alignment: .top, spacing: 11) {
            Text("\(i+1)").font(.system(size: 14, weight: .bold, design: .rounded)).frame(width: 30, height: 30)
                .foregroundStyle(active ? Color.white : Color.lagoon).background(
                    active ? Color.solidTeal : Color.tide, in: Circle())
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(p?.name ?? "地点").font(.system(size: 16, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 3)
                    if let fixed = item.fixedMinute {
                        Label(Dates.clock(fixed), systemImage: "lock.fill").font(.callout).foregroundStyle(Color.lagoon)
                    } else if !slot.approximate {
                        Text(Dates.clock(slot.arrive)).monospacedDigit()
                    }
                }
                HStack(spacing: 9) {
                    Text("停留 \(item.plannedDuration) 分钟")
                    if let p { Text(p.category).lineLimit(1) }
                    if p?.point.map(atlas.compatible) != true {
                        Button("定位") { target = p }.buttonStyle(.plain).foregroundStyle(Color.lagoon)
                    }
                }.foregroundStyle(Color.slate).font(.callout)
                if !item.note.isEmpty { Text(item.note).lineLimit(2).font(.callout).foregroundStyle(Color.slate) }
                if slot.late > 0 {
                    Label("预计晚到 \(slot.late) 分钟", systemImage: "clock.badge.exclamationmark").foregroundStyle(
                        Color.ember)
                } else if slot.approximate && item.fixedMinute != nil {
                    Text("前一段用时待确认").font(.caption).foregroundStyle(Color.ember)
                }
                if slot.depart >= 1440 { Text("跨至次日").font(.caption).foregroundStyle(Color.ember) }
            }
            Menu {
                Button("编辑", systemImage: "square.and.pencil") { plan.editItem = item }
                Button("记账", systemImage: "creditcard") { bill = BillDraft(stop: item.id) }
                Button("写记录", systemImage: "book") { note = NoteDraft(stop: item.id) }
                Divider()
                Button("上移") { if i > 0 { plan.move(item, to: plan.dayID, before: plan.stops[i - 1].id) } }.disabled(
                    i == 0)
                Button("下移") {
                    plan.move(item, to: plan.dayID, before: i + 2 < plan.stops.count ? plan.stops[i + 2].id : nil)
                }.disabled(i + 1 == plan.stops.count)
                if plan.days.count > 1 {
                    Menu("移动到") {
                        ForEach(plan.days.filter { $0.id != plan.dayID }) { d in
                            Button(d.date + " " + d.city) { plan.move(item, to: d.id, before: nil) }
                        }
                    }
                }
                Button("从行程移除", systemImage: "minus.circle", role: .destructive) { deletion = item }
            } label: {
                Image(systemName: "ellipsis").frame(width: 21, height: 22).foregroundStyle(Color.slate)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("更多操作")
        }.padding(12).background(
            active ? Color.tide.opacity(0.48) : Color.linen, in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(active ? Color.lagoon.opacity(0.7) : Color.clear))
        .contentShape(Rectangle()).onTapGesture(count: 2) { plan.editItem = item }.onTapGesture {
            plan.selected = item.id
        }
        .draggable("stop/" + item.id)
    }
    @ViewBuilder private var selectionPanel: some View {
        if let id = plan.selected, let slot = slots.first(where: { $0.id == id }), let p = plan.place(slot.stop.placeId)
        {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(p.name).font(.headline).lineLimit(2)
                    if !p.address.isEmpty {
                        Text(p.address).font(.callout).foregroundStyle(Color.slate).lineLimit(2).textSelection(.enabled)
                    }
                    HStack {
                        Button("编辑") { plan.editItem = slot.stop }
                        Button("记账") { bill = BillDraft(stop: id) }
                        Button("写记录") { note = NoteDraft(stop: id) }
                    }.buttonStyle(.plain).foregroundStyle(Color.lagoon)
                }
                Spacer()
                Button {
                    plan.selected = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }.buttonStyle(.plain).foregroundStyle(Color.slate)
            }.padding(14).frame(maxWidth: 320, alignment: .leading).panel(15).shadow(
                color: .black.opacity(0.1), radius: 8, y: 2
            ).padding(16)
        }
    }

}

struct OfflineSummary: View {
    @ObservedObject var plan: Planner
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("七日概览").font(.title2.bold())
            Text("离线预览 · 打开应用后查询地图").foregroundStyle(Color.slate)
            ForEach(Array(plan.days.prefix(7).enumerated()), id: \.element.id) { i, d in
                HStack {
                    Text("\(i+1)").font(.headline).frame(width: 36)
                    Text(d.city).font(.headline)
                    Spacer()
                    Text("\((try? plan.store.stops(day:d.id).count) ?? 0) 站").pill()
                }.padding(12).panel()
            }
            Spacer()
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color.tide)
    }
}
