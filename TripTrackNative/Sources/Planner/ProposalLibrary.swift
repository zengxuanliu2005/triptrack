import SwiftUI
import TripCore
import UniformTypeIdentifiers

struct ProposalLibrary: View {
    @ObservedObject var plan: Planner
    @ObservedObject var atlas: Atlas
    let offline: Bool
    @State private var batches: [Batch] = []
    @State private var batch = ""
    @State private var rows: [ReviewItem] = []
    @State private var chosen = Set<String>()
    @State private var day = ""
    @State private var preview: PlanPreview?
    @State private var problem = ""
    @State private var ask = false
    @State private var editing = false
    @State private var importing = false
    @State private var current = false
    @State private var matches: [String: Point] = [:]
    @State private var checking = false
    @State private var lookup: Task<Void, Never>?
    private var available: [ReviewItem] { rows.filter { $0.decision == nil && $0.issue == nil } }
    private var displayed: PublishedPlan? { current ? preview?.original : preview?.proposed }
    private var visits: [Stop] { displayed?.planned(day) ?? [] }
    private var city: String { plan.days.first { $0.id == day }?.city ?? "" }
    private var pins: [Pin] {
        visits.enumerated().compactMap { i, s in
            guard let p = displayed?.places.first(where: { $0.id == s.placeId }), let point = p.point,
                atlas.compatible(point)
            else { return nil }
            return Pin(id: s.id, number: i + 1, title: p.name, point: point)
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            tools
            Divider()
            if batches.isEmpty {
                Spacer()
                EmptyPanel(icon: "square.stack.3d.up", title: "暂无方案", hint: "保存旅行偏好后，可让 Agent 提交方案或导入方案文件。")
                Spacer()
            } else {
                HStack(spacing: 0) {
                    checklist.frame(width: 289)
                    Divider()
                    comparison
                }
            }
        }
        .onAppear { load() }
        .onChange(of: plan.pending.map(\.id)) { _, _ in load() }
        .onDisappear {
            lookup?.cancel()
            atlas.resetRoute()
            atlas.resetSearch()
        }
        .sheet(isPresented: $editing) { PlanningBrief(plan: plan, atlas: atlas) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if plan.perform(
                "方案已导入",
                {
                    try require(
                        (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 1_000_000, "文件超过 1 MB")
                    let data = try Data(contentsOf: url)
                    batch = try plan.store.submitJSON(
                        data, trip: plan.tripID, title: url.deletingPathExtension().lastPathComponent,
                        request: "file-" + plan.tripID + "-" + Codec.hash(data)
                    ).id
                })
            {
                load()
            }
        }
        .confirmationDialog(
            "确认将所选 \(chosen.count) 项写入「" + (plan.trip?.name ?? "") + "」？", isPresented: $ask, titleVisibility: .visible
        ) {
            Button("确认采用") {
                if let preview, plan.perform("已采用方案", { try plan.store.adopt(preview) }) { load() }
            }
            Button("取消", role: .cancel) {}
        }
    }
    private var tools: some View {
        HStack(spacing: 12) {
            Text("方案").font(.title2.bold())
            if !batches.isEmpty {
                Picker(
                    "选择方案",
                    selection: Binding(
                        get: { batch },
                        set: { id in
                            batch = id
                            openBatch()
                        })
                ) {
                    ForEach(batches) { b in Text(b.sourceRef + (b.status == "reviewed" ? " · 已处理" : "")).tag(b.id) }
                }.labelsHidden().frame(maxWidth: 245)
            }
            Spacer()
            Button("规划偏好") { editing = true }
            Button("导入方案") { importing = true }
            Button {
                plan.perform {}
                load()
            } label: {
                Image(systemName: "arrow.clockwise")
            }.help("刷新")
            Button("采用所选") { ask = true }.buttonStyle(Primary()).disabled(chosen.isEmpty || preview == nil || checking)
                .opacity(chosen.isEmpty || preview == nil || checking ? 0.45 : 1)
        }.padding(.horizontal, 20).frame(height: 62)
    }
    private func relevant(_ r: ReviewItem) -> Bool {
        let p = r.proposal
        if p.dayId == day { return true }
        if p.kind == "move", preview?.original.planned(day).contains(where: { $0.id == p.itemId }) == true {
            return true
        }
        guard let d = plan.days.first(where: { $0.id == day }) else { return false }
        return [p.start, p.end].compactMap { $0 }.contains { $0.hasPrefix(d.date) }
    }
    private var checklist: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(chosen.count == available.count ? "清空" : "全选") {
                    chosen = chosen.count == available.count ? [] : Set(available.map(\.id))
                    rebuild()
                }
                Button("只选当天") {
                    chosen = Set(available.filter(relevant).map(\.id))
                    rebuild()
                }.disabled(day.isEmpty)
                Spacer()
                Button(checking ? "停止" : "地图核对") {
                    if checking {
                        lookup?.cancel()
                        checking = false
                    } else {
                        verify()
                    }
                }.disabled(chosen.isEmpty || offline)
            }
            if !problem.isEmpty { Text(problem).font(.callout).foregroundStyle(Color.ember) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(rows) { row in
                        let p = row.proposal
                        Toggle(
                            isOn: Binding(
                                get: { chosen.contains(row.id) },
                                set: { checked in
                                    if checked { chosen.insert(row.id) } else { chosen.remove(row.id) }
                                    rebuild()
                                })
                        ) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(
                                    verbatim: p.name ?? preview?.original.stops.first(where: { $0.id == p.itemId })
                                        .flatMap { plan.place($0.placeId)?.name } ?? "移动地点"
                                ).font(.headline)
                                if p.kind == "booking" {
                                    Text(p.schedule == true ? "预订并排入行程" : "加入预订").pill()
                                    Text(
                                        verbatim: [p.origin?.name, p.destination?.name].compactMap { $0 }.joined(
                                            separator: " → "))
                                    Text(verbatim: [p.start, p.end].compactMap { $0 }.joined(separator: "\n")).font(
                                        .caption.monospacedDigit())
                                } else {
                                    Text(
                                        [plan.days.first { $0.id == p.dayId }?.date, p.city, row.group].compactMap {
                                            $0
                                        }.joined(separator: " · ")
                                    ).font(.caption)
                                }
                                if let labels = p.highlights {
                                    Text(labels.joined(separator: " · ")).font(.callout).foregroundStyle(Color.lagoon)
                                }
                                if let evidence = p.evidence {
                                    Text(verbatim: evidence).font(.caption).foregroundStyle(Color.slate).lineLimit(4)
                                }
                                if let issue = row.issue { Text(issue).foregroundStyle(Color.ember) }
                                if let decision = row.decision {
                                    Text(decision == "accepted" ? "已采用" : "已拒绝").foregroundStyle(Color.slate)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.toggleStyle(.checkbox).disabled(row.decision != nil || row.issue != nil || checking)
                            .padding(12).panel(11)
                    }
                }
            }
        }.padding(14)
    }
    @ViewBuilder private var comparison: some View {
        if let preview {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(plan.days) { d in
                            Button {
                                day = d.id
                            } label: {
                                Text(String(d.date.suffix(5)) + " " + d.city + (preview.changed(d.id) ? " •" : ""))
                                    .padding(.horizontal, 11).frame(height: 32)
                                    .background(
                                        d.id == day ? Color.solidTeal : Color.tide,
                                        in: RoundedRectangle(cornerRadius: 9)
                                    )
                                    .foregroundStyle(d.id == day ? Color.white : Color.ink)
                            }.buttonStyle(.plain)
                        }
                    }.padding(12)
                }
                HStack {
                    Picker("地图", selection: $current) {
                        Text("当前").tag(true)
                        Text("方案").tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 136)
                    Spacer()
                    let legs = atlas.estimates.values.map { $0.leg.minutes }
                    if !legs.isEmpty {
                        Text("已测 \(legs.count) 段 · \(legs.reduce(0,+)) 分钟").foregroundStyle(Color.slate)
                    }
                    if pins.count < visits.count { Text("\(visits.count-pins.count) 站待定位").pill(.ember) }
                }.padding(.horizontal, 14).padding(.bottom, 10)
                if !offline && !pins.isEmpty {
                    AtlasView(plan: plan, atlas: atlas, pins: pins, previewRows: visits).frame(
                        minHeight: 140, maxHeight: 280)
                }
                Divider()
                HStack(spacing: 12) {
                    itinerary(preview.original, "当前行程", false)
                    itinerary(preview.proposed, "建议行程", true)
                }.padding(14)
                    .frame(minHeight: 180)
            }
            .task(id: visits) {
                atlas.resetRoute()
                if !offline && !pins.isEmpty { await atlas.route(visits, places: displayed?.places ?? [], city: city) }
            }
        } else {
            Spacer()
            Text(problem.isEmpty ? "请选择方案" : "请调整左侧选项").foregroundStyle(Color.slate)
            Spacer()
        }
    }
    private func itinerary(_ p: PublishedPlan, _ title: String, _ proposed: Bool) -> some View {
        let rows = p.planned(day)
        let start = plan.days.first { $0.id == day }?.startMinute ?? 540
        let slots = schedule(rows, start: start, routes: (current != proposed) ? atlas.estimates.mapValues(\.leg) : [:])
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("\(rows.count) 站").foregroundStyle(Color.slate)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(slots.enumerated()), id: \.element.id) { i, slot in
                        let place = p.places.first { $0.id == slot.stop.placeId }
                        let prior = preview?.original.stops.first { $0.id == slot.id }
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i+1)").font(.caption.bold()).frame(width: 22, height: 22).background(
                                Color.tide, in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text(place?.name ?? "待核实").fontWeight(.semibold).lineLimit(2)
                                let clock =
                                    slot.approximate && slot.stop.fixedMinute == nil ? "时间待定" : Dates.clock(slot.arrive)
                                Text(clock + " · \(slot.stop.plannedDuration) 分钟").font(.caption).foregroundStyle(
                                    Color.slate)
                                if slot.late > 0 {
                                    Text("时间冲突 · 晚 \(slot.late) 分钟").foregroundStyle(Color.ember).font(.caption)
                                }
                                if place?.verified != true { Text("待定位").font(.caption).foregroundStyle(Color.ember) }
                            }
                            Spacer(minLength: 0)
                            if proposed && prior == nil {
                                Text("新增").pill()
                            } else if proposed && prior != slot.stop {
                                Text("移动").pill()
                            } else if !proposed
                                && preview?.proposed.planned(day).contains(where: { $0.id == slot.id }) == false
                            {
                                Text("移出").pill(.ember)
                            }
                        }.padding(9).panel(10)
                    }
                    if rows.isEmpty { Text("暂无安排").foregroundStyle(Color.slate) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func load() {
        do {
            batches = try plan.store.batches(plan.tripID).filter { $0.status != "draft" }
            if !batches.contains(where: { $0.id == batch }) { batch = batches.first?.id ?? "" }
            day = plan.dayID
            openBatch()
        } catch { problem = error.localizedDescription }
    }
    private func openBatch() {
        lookup?.cancel()
        checking = false
        matches = [:]
        current = false
        preview = nil
        do {
            rows = batch.isEmpty ? [] : try plan.store.items(batch)
            chosen = Set(available.map(\.id))
            rebuild()
            if let date = plan.days.first(where: { preview?.changed($0.id) == true }) { day = date.id }
        } catch { problem = error.localizedDescription }
    }
    private func rebuild() {
        problem = ""
        preview = nil
        guard !rows.isEmpty else { return }
        let selected = rows.filter { chosen.contains($0.id) }
        let decisions = selected.map { r in
            Decision(
                r.id, merge: r.proposal.placeId ?? matchingPlace(r), location: matches[r.id],
                endpointLocations: [0: matches[r.id + "/0"], 1: matches[r.id + "/1"]].compactMapValues { $0 })
        }
        do {
            preview = try plan.store.preview(decisions, items: rows)
        } catch { problem = (error as? TripError)?.errorDescription ?? "方案有冲突，请刷新或逐项审核" }
    }
    private func matchingPlace(_ row: ReviewItem) -> String? {
        let address = row.proposal.address ?? ""
        let matches = plan.library.filter {
            row.duplicateIDs.contains($0.id) && (address.isEmpty || $0.address == address)
        }
        return matches.count == 1 ? matches[0].id : nil
    }
    private func verify() {
        let pending = rows.filter { chosen.contains($0.id) }
        checking = true
        lookup = Task { @MainActor in
            var hasSearched = false
            for row in pending {
                let p = row.proposal
                let endpoints: [(String, String, String, String)] =
                    p.kind == "place"
                    ? [(row.id, p.name ?? "", p.city ?? "", p.address ?? "")]
                    : [p.origin, p.destination].enumerated().compactMap { i, e in
                        guard let e else { return nil }
                        return (row.id + "/\(i)", e.name, e.city, e.address ?? "")
                    }
                for (id, name, region, address) in endpoints {
                    guard !Task.isCancelled else { return }
                    if hasSearched {
                        do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    }
                    hasSearched = true
                    await atlas.search(name, city: region)
                    guard !Task.isCancelled else { return }
                    let options = atlas.hits.filter {
                        PlaceQuery.matchesBranch(
                            city: region, name: name, address: address, result: $0.name, locality: $0.locality,
                            candidateAddress: $0.address)
                    }
                    matches[id] = options.count == 1 ? options[0].point : nil
                }
            }
            if !Task.isCancelled {
                atlas.resetSearch()
                checking = false
                rebuild()
            }
        }
    }
}
