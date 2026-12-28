import SwiftUI
import TripCore

struct ReviewView: View {
    @ObservedObject var plan: Planner
    @ObservedObject var atlas: Atlas
    @State private var candidates = [String: [Hit]]()
    @State private var match = [String: UUID]()
    @State private var checking = false
    @State private var checkTask: Task<Void, Never>?
    @State private var checked = 0
    @State private var selected = Set<String>()
    @State private var folded = Set<String>()
    @State private var targets = [String: String]()
    @State private var filter = ""
    @State private var accept = true
    @State private var confirm = false
    @State private var preview = [ReviewItem]()
    @State private var combineSources = false
    private var repeated: Int {
        let keys = selectedVisible.compactMap(\.samePlan)
        return keys.count - Set(keys).count
    }
    private var visible: [ReviewItem] {
        plan.pending.filter {
            filter.isEmpty
                || ($0.group + ($0.proposal.name ?? "") + ($0.proposal.city ?? "") + $0.source)
                    .localizedCaseInsensitiveContains(filter)
        }
    }
    private var groups: [String] { Set(visible.map(\.group)).sorted() }
    private var selectedVisible: [ReviewItem] { visible.filter { selected.contains($0.id) } }
    private var incomplete: Bool {
        selectedVisible.contains { $0.issue != nil || (!$0.duplicateIDs.isEmpty && (targets[$0.id] ?? "").isEmpty) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("逐项审核").font(.title2.bold())
                Text("\(plan.pending.count) 项").pill()
                Spacer()
                TextField("筛选来源、城市、名称", text: $filter).textFieldStyle(.roundedBorder).frame(width: 213)
                Button {
                    plan.perform("方案已刷新") {}
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }

            if plan.pending.isEmpty {
                Spacer()
                EmptyPanel(icon: "tray", title: "没有待审核的内容", hint: "导入的候选地点和预订将在这里显示。")
                Spacer()
            } else {
                HStack {
                    Button("全选") { selected.formUnion(visible.map(\.id)) }
                    Button("反选") { selected.formSymmetricDifference(visible.map(\.id)) }
                    Button("清空") { selected = [] }
                    Button(checking ? "停止核对 · 已查 \(checked)" : "地图核对") { resolve() }
                        .disabled(!checking && selectedVisible.isEmpty)
                        .help("仅向当前地图服务发送勾选地点的城市和名称")
                    Spacer()
                    Text("已选 \(selectedVisible.count) 项").fontWeight(.medium)
                    Button("拒绝") { prompt(false) }.disabled(selectedVisible.isEmpty)
                    Button("确认导入") { prompt(true) }.buttonStyle(Primary()).disabled(
                        selectedVisible.isEmpty || incomplete || checking
                    )
                    .opacity(selectedVisible.isEmpty || incomplete ? 0.45 : 1)
                }
                if repeated > 0 {
                    Toggle("合并 \(repeated) 条安排相同的地点，只排一次并保留所有来源", isOn: $combineSources)
                        .toggleStyle(.checkbox)
                }
                if incomplete { Text("存在重复或过期待选项，请先处理标记项。").foregroundStyle(Color.ember) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(groups, id: \.self) { key in
                            let rows = visible.filter { $0.group == key }
                            HStack {
                                Button {
                                    if !folded.insert(key).inserted { folded.remove(key) }
                                } label: {
                                    Label(
                                        "\(key)  ·  \(rows.count)",
                                        systemImage: folded.contains(key) ? "chevron.right" : "chevron.down")
                                }
                                .font(.headline).buttonStyle(.plain)
                                Spacer()
                                Button("整组选取") { selected.formUnion(rows.map(\.id)) }.buttonStyle(.plain)
                                    .foregroundStyle(Color.lagoon)
                            }.padding(.horizontal, 5).padding(.top, 8)
                            if !folded.contains(key) {
                                ForEach(rows) { item in row(item) }
                            }
                        }
                    }
                }
            }
        }.padding(23)
            .onDisappear {
                checkTask?.cancel()
                atlas.resetSearch()
            }
            .confirmationDialog(
                accept ? "确认将这 \(preview.count) 项加入「\(plan.trip?.name ?? "")」？" : "确认拒绝选中的 \(preview.count) 项？",
                isPresented: $confirm, titleVisibility: .visible
            ) {
                Button(accept ? "确认写入旅行" : "拒绝选中项", role: accept ? nil : .destructive) {
                    let decisions = preview.map { item -> Decision in
                        let merge = targets[item.id] ?? ""
                        let hit = candidates[item.id]?.first(where: { $0.id == match[item.id] })
                        return Decision(
                            item.id, accept: accept, merge: merge.isEmpty || merge == "new" ? nil : merge,
                            distinct: merge == "new", location: hit?.point, address: hit?.address)
                    }
                    if plan.perform(
                        accept ? "已导入 \(preview.count) 项" : "已拒绝 \(preview.count) 项",
                        {
                            try plan.store.decide(decisions, preview: preview, combineSources: accept && combineSources)
                        })
                    {
                        selected.subtract(preview.map(\.id))
                        combineSources = false
                        preview = []
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .onChange(of: selectedVisible.map(\.id)) { _, _ in combineSources = false }
    }
    func resolve() {
        if checking {
            checkTask?.cancel()
            atlas.resetSearch()
            checking = false
            return
        }
        let list = selectedVisible.filter { $0.proposal.kind == "place" }
        guard !list.isEmpty else {
            plan.toast("已选内容中没有地点")
            return
        }
        checking = true
        checked = 0
        checkTask = Task { @MainActor in
            var failures = 0
            for row in list {
                if Task.isCancelled { return }
                let p = row.proposal
                guard let name = p.name, let city = p.city else { continue }
                await atlas.search(name, city: city)
                if Task.isCancelled { return }
                let hits = atlas.hits
                candidates[row.id] = hits
                let exact = hits.filter {
                    PlaceQuery.matchesBranch(
                        city: city, name: name, address: p.address ?? "", result: $0.name, locality: $0.locality,
                        candidateAddress: $0.address)
                }
                match[row.id] = exact.count == 1 ? exact.first?.id : nil
                checked += 1
                failures = hits.isEmpty ? failures + 1 : 0
                if failures >= 3 { break }
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            if !Task.isCancelled {
                checking = false
                atlas.resetSearch()
                plan.toast("已核对 \(checked) 项。请确认选中的位置，再导入。")
            }
        }
    }
    func prompt(_ value: Bool) {
        preview = selectedVisible
        accept = value
        confirm = true
    }
    func row(_ item: ReviewItem) -> some View {
        let p = item.proposal
        let chosen = selected.contains(item.id)
        return HStack(alignment: .top, spacing: 14) {
            Toggle(
                "选择",
                isOn: Binding(
                    get: { chosen },
                    set: { value in
                        if value { selected.insert(item.id) } else { selected.remove(item.id) }
                    })
            ).toggleStyle(.checkbox).labelsHidden().padding(.top, 4)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(verbatim: p.name ?? "调整顺序").font(.system(size: 16, weight: .semibold))
                    if let city = p.city { Text(verbatim: city).pill() }
                    if let d = plan.days.first(where: { $0.id == p.dayId }) { Text(d.date).pill() }
                    if let n = p.duration { Text("\(n) 分钟").font(.callout).foregroundStyle(Color.slate) }
                    Spacer()
                    if let link = p.url, let url = URL(string: link) { Link(url.host ?? "来源", destination: url) }
                }
                if let address = p.address { Text(verbatim: address).foregroundStyle(Color.slate) }
                if let note = p.evidence { Text(verbatim: note).lineLimit(4) }
                if p.kind == "move" { adjustment(p) }
                if p.kind == "booking" {
                    Text(verbatim: "\(p.start ?? "") → \(p.end ?? "") · \(p.reference ?? "未填订单编号")")
                }
                if let hits = candidates[item.id], (targets[item.id] ?? "").isEmpty || targets[item.id] == "new" {
                    if hits.isEmpty {
                        Text("暂未匹配，导入后仍可定位").foregroundStyle(Color.ember)
                    } else {
                        Picker("地图位置", selection: Binding(get: { match[item.id] }, set: { match[item.id] = $0 })) {
                            Text("暂不绑定").tag(Optional<UUID>.none)
                            ForEach(hits) { hit in Text(hit.name + " · " + hit.address).tag(Optional(hit.id)) }
                        }.frame(maxWidth: 500)
                    }
                }
                if let issue = item.issue { Text(issue).foregroundStyle(Color.ember) }
                if !item.duplicateIDs.isEmpty {
                    Picker("可能重复", selection: Binding(get: { targets[item.id] ?? "" }, set: { targets[item.id] = $0 }))
                    {
                        Text("选择合并目标").tag("")
                        ForEach(plan.library.filter { item.duplicateIDs.contains($0.id) }) { v in
                            Text("合并到 \(v.name) · \(v.address.isEmpty ? String(v.id.prefix(6)):v.address)").tag(v.id)
                        }
                        Text("保留为另一处地点").tag("new")
                    }.frame(maxWidth: 410).foregroundStyle(Color.ember)
                }
                HStack {
                    Text(verbatim: item.source).font(.caption).foregroundStyle(Color.slate).lineLimit(1)
                    if p.kind == "place" {
                        if match[item.id] == nil { Text("定位待核对").pill(.ember) } else { Text("已匹配候选").pill() }
                    }
                }
            }
        }.padding(15).panel().overlay(RoundedRectangle(cornerRadius: 13).stroke(chosen ? Color.lagoon : .clear))
    }
    func adjustment(_ p: Proposal) -> some View {
        let original = plan.days.compactMap { d -> String? in
            guard let list = try? plan.store.stops(day: d.id), let i = list.firstIndex(where: { $0.id == p.itemId })
            else { return nil }
            return "\(plan.place(list[i].placeId)?.name ?? "地点") · \(d.date) 第 \(i+1) 站"
        }.first
        let target = plan.days.first { $0.id == p.dayId }
        let after = target.flatMap { try? plan.store.stops(day: $0.id) }?.first(where: { $0.id == p.beforeId })
        return Text(
            "\(original ?? "原站点已变化") → \(target?.date ?? "") \(after.flatMap{plan.place($0.placeId)?.name}.map{$0+"之前"} ?? "末尾")"
        )
    }
}
