import SwiftUI
import TripCore
import UniformTypeIdentifiers

struct PlanningBrief: View {
    @State private var travel: Mode = .walk
    @State private var routing: Task<Void, Never>?
    @State private var progress = ""

    @ObservedObject var plan: Planner
    @ObservedObject var atlas: Atlas
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var picked = Set<String>()
    @State private var query = ""
    @State private var problem = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("规划偏好").font(.title2.bold())
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") { save(copy: false) }
                Button("保存并复制规划请求") { save(copy: true) }.buttonStyle(Primary())
            }
            Text(plan.trip?.name ?? "").font(.headline)
            TextField("例如：上午拍建筑，午饭找本地菜，下午少走路", text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(3...6)
            HStack {
                Text("必去地点 · \(picked.count)").font(.headline)
                Spacer()
                TextField("搜索全部收藏", text: $query).textFieldStyle(.roundedBorder).frame(width: 187)
            }
            List(
                plan.library.filter {
                    query.isEmpty || ($0.name + $0.city + $0.category).localizedCaseInsensitiveContains(query)
                }
            ) { p in
                Toggle(
                    isOn: Binding(
                        get: { picked.contains(p.id) },
                        set: { enabled in if enabled { picked.insert(p.id) } else { picked.remove(p.id) } })
                ) {
                    HStack {
                        Text(p.name)
                        Spacer()
                        Text(p.city + " · " + p.category).foregroundStyle(Color.slate)
                    }
                }.toggleStyle(.checkbox)
            }
            HStack {
                Picker("交通", selection: $travel) { ForEach(Mode.allCases) { m in Text(m.title).tag(m) } }.frame(
                    width: 130
                ).disabled(routing != nil)
                Button(routing == nil ? "测算必去点间路程" : "停止") {
                    if let routing {
                        routing.cancel()
                        self.routing = nil
                        progress = "已停止"
                    } else {
                        measure()
                    }
                }.disabled(routing == nil && !(2...6).contains(picked.count)).help("选择 2 至 6 个已定位地点，通过当前地图服务测算双向路程")
                Text(progress).font(.caption).foregroundStyle(Color.slate)
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(Color.ember) }
        }.padding(22).frame(width: 580, height: 540)
            .onDisappear { routing?.cancel() }
            .onAppear {
                do {
                    text = try plan.store.meta("brief/" + plan.tripID, String.self) ?? ""
                    picked = Set(try plan.store.meta("must/" + plan.tripID, [String].self) ?? [])
                } catch { problem = "读取规划偏好失败" }
            }
    }
    private func measure() {
        let stops = plan.library.filter { picked.contains($0.id) }
        guard stops.count == picked.count, stops.allSatisfy({ $0.point.map(atlas.compatible) == true }) else {
            problem = "请先用同一地图核实所选地点"
            return
        }
        let trip = plan.tripID
        problem = ""
        let total = stops.count * (stops.count - 1)
        routing = Task { @MainActor in
            var facts = [RouteFact]()
            var checked = 0
            for a in stops {
                for b in stops where a.id != b.id {
                    guard !Task.isCancelled, let origin = a.point, let end = b.point else { return }
                    progress = "已测 \(checked) / \(total)"
                    let pair = Pair(a: origin, b: end, mode: travel, city: a.city)
                    if let result = try? await atlas.measure(pair),
                        let fact = RouteFact(from: a, to: b, mode: travel, leg: result.leg)
                    {
                        facts.append(fact)
                    }
                    checked += 1
                    try? await Task.sleep(for: .milliseconds(320))
                }
            }
            guard !Task.isCancelled else { return }
            do {
                try plan.store.saveMeta("route-preview/" + trip, facts)
                progress = "可用 \(facts.count) / \(total) 段 · 10 分钟内有效"
            } catch { problem = "路程保存失败" }
            routing = nil
        }
    }
    private func save(copy: Bool) {
        do {
            try plan.store.saveMeta("brief/" + plan.tripID, try clean(text, 4000, optional: true))
            try plan.store.saveMeta("must/" + plan.tripID, picked.sorted())
            if copy {
                let prompt =
                    "使用 $triptrack-plan 为「" + (plan.trip?.name ?? "") + "」规划行程。旅行 ID " + plan.tripID
                    + "。请读取已选必去地点、规划偏好和预订，结合收藏与真实路程，提交到「方案」供我预览。"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(prompt, forType: .string)
            }
            plan.toast(copy ? "已复制规划请求" : "已保存规划偏好")
            dismiss()
        } catch { problem = "未能保存，请检查内容长度和存储空间" }
    }
}

struct ReservationsPage: View {
    @ObservedObject var plan: Planner
    @State private var importing = false
    @State private var attachment: Reservation?
    @State private var attachments = [String: [String]]()
    @State private var query = ""
    private var orders: [Reservation] {
        (plan.live?.state?.reservations ?? []).filter { b in
            query.isEmpty || (b.name + b.type + (b.reference ?? "") + b.start).localizedCaseInsensitiveContains(query)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("预订").font(.title2.bold())
                Spacer()
                TextField("搜索酒店、车次、航班", text: $query).frame(width: 188).textFieldStyle(.roundedBorder)
            }
            if orders.isEmpty {
                Spacer()
                EmptyPanel(
                    icon: "ticket", title: query.isEmpty ? "暂无预订" : "没有匹配的预订",
                    hint: query.isEmpty ? "在「方案」中确认的预订会显示在这里。" : "试试其他名称或日期。")
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(orders) { b in card(b) }
                    }
                }
            }
        }.padding(20).onAppear { reload() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                guard case .success(let file) = result else { return }
                let access = file.startAccessingSecurityScopedResource()
                defer { if access { file.stopAccessingSecurityScopedResource() } }
                guard let attachment else { return }
                plan.perform {
                    let name = try plan.store.importMaterial(file).lastPathComponent
                    var names = attachments[attachment.id] ?? []
                    names.append(name)
                    try plan.store.saveMeta("files/" + attachment.id, names)
                    attachments[attachment.id] = names
                    plan.toast("已保存在此 Mac")
                }
            }
    }
    private func reload() {
        do {
            for b in plan.live?.state?.reservations ?? [] {
                attachments[b.id] = try plan.store.meta("files/" + b.id, [String].self)
            }
        } catch { plan.error = "未能读取订单附件" }
    }
    private func card(_ b: Reservation) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(b.type).pill()
                Text(b.name).font(.title3.bold())
                if let code = b.reference { Text(code).foregroundStyle(Color.slate).textSelection(.enabled) }
                Spacer()
                Button("添加附件", systemImage: "paperclip") {
                    attachment = b
                    importing = true
                }
            }
            if let live = plan.live, let s = live.state {
                let stops = b.suggestions(s.plan)
                ForEach(0..<2, id: \.self) { i in
                    HStack {
                        Text(b.labels[i]).foregroundStyle(Color.slate)
                        Text(b.dates[i] + "  " + b.times[i]).monospacedDigit()
                        if let id = (i == 0 ? b.origin : b.destination), let place = plan.place(id) {
                            Text(place.name).fontWeight(.medium)
                            if place.point == nil { Text("待定位").pill(.ember) }
                        }
                        Spacer()
                        if let stop = stops.first(where: { $0.side == i }) {
                            if stop.added(in: s) {
                                Button("查看当天") { plan.showDay(stop.day) }
                            } else {
                                Button("加入当天") { schedule(s, [stop]) }
                            }
                        } else {
                            Text("未排入").foregroundStyle(Color.slate)
                        }
                    }
                }
                if stops.count == 2 && stops.allSatisfy({ !$0.added(in: s) }) {
                    Button("两站一起加入") { schedule(s, stops) }.buttonStyle(Primary())
                }
            }
            ForEach(attachments[b.id] ?? [], id: \.self) { filename in
                Button(filename, systemImage: "doc") {
                    do {
                        let file = try plan.store.inboxFiles().first { $0.lastPathComponent == filename }
                        let archived = plan.store.inbox.appendingPathComponent("Processed").appendingPathComponent(
                            filename)
                        guard !filename.contains("/"), FileManager.default.fileExists(atPath: (file ?? archived).path)
                        else { throw TripError("找不到附件") }
                        NSWorkspace.shared.activateFileViewerSelecting([file ?? archived])
                    } catch { plan.error = "找不到本机附件" }
                }.buttonStyle(.plain).foregroundStyle(Color.lagoon)
            }
        }.padding(18).panel(16)
    }
    private func schedule(_ s: TravelState, _ rows: [QuickStop]) {
        plan.perform("已加入计划") { try plan.store.scheduleOrders(s, stops: rows) }
    }
}
