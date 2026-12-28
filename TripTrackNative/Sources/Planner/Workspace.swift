import SwiftUI
import TripCore
import UniformTypeIdentifiers

struct Workspace: View {
    @ObservedObject var plan: Planner
    @StateObject private var atlas = Atlas()
    @Environment(\.scenePhase) var phase
    var offlinePreview = false
    var demo = false
    @AppStorage("mac.theme") private var theme = "system"
    @State var collapsed = false
    @State private var choosingTrip = false
    @State private var preferences = false
    @State private var askArchive = false
    @State private var showSync = false
    @State private var phoneExport = false
    @State private var phoneFile: TripFileDocument?
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                if let trip = plan.trip {
                    header(trip)
                    Divider()
                    switch plan.section {
                    case .plan: DailyView(plan: plan, atlas: atlas, offlinePreview: offlinePreview)
                    case .proposals: ProposalLibrary(plan: plan, atlas: atlas, offline: offlinePreview).id(plan.tripID)
                    case .bookings: ReservationsPage(plan: plan).id(plan.tripID)
                    case .favorites: LibraryView(plan: plan, atlas: atlas)
                    case .review: ReviewView(plan: plan, atlas: atlas).id(plan.tripID)
                    case .source: Materials(plan: plan)
                    case .journey, .calendar, .journal, .ledger:
                        if let live = plan.live {
                            TravelHub(
                                model: live,
                                desktopTab: plan.section == .calendar
                                    ? 2 : plan.section == .ledger ? 4 : (plan.section == .journal ? 3 : 0)
                            )
                            .id(trip.id)
                            .onChange(of: live.dayID) { _, id in
                                if plan.days.contains(where: { $0.id == id }) && plan.dayID != id {
                                    plan.perform { plan.dayID = id }
                                }
                            }
                        }
                    case .mobile: FieldPreview(plan: plan).id(plan.dayID)
                    }
                } else {
                    Spacer()
                    EmptyPanel(icon: "map", title: "还没有旅行", hint: "可以先选城市，稍后再定日期。")
                    Button("新建旅行") { plan.newTrip = true }.buttonStyle(Primary())
                    if !demo {
                        Button("查看关西七日示例") { openWindow(id: "sample") }.buttonStyle(.plain).foregroundStyle(
                            Color.lagoon
                        ).padding(.top, 12)
                    }
                    Spacer()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.linen)
        }
        .foregroundStyle(Color.ink)
        .tint(Color.lagoon)
        .frame(minWidth: 1024, minHeight: 656)
        .focusedSceneObject(plan)
        .preferredColorScheme(theme == "system" ? nil : theme == "dark" ? .dark : .light)
        .sheet(isPresented: $preferences) { DesktopPreferences(theme: $theme, plan: plan) }
        .overlay(alignment: .bottom) {
            if let n = plan.notice {
                Text(n).font(.callout.weight(.medium)).foregroundStyle(.white).padding(.horizontal, 16).padding(
                    .vertical, 10
                )
                .background(Color.solidTeal, in: Capsule()).shadow(radius: 6, y: 3).padding(.bottom, 24)
                .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $plan.newTrip) { TripForm(plan: plan, editing: false) }
        .sheet(isPresented: $plan.editingTrip) { TripForm(plan: plan, editing: true) }
        .sheet(item: $plan.editItem) { StopForm(plan: plan, item: $0) }
        .sheet(isPresented: $showSync) { if let live = plan.live { SyncPanel(model: live) } }
        .fileExporter(
            isPresented: $phoneExport, document: phoneFile, contentType: .json, defaultFilename: "TripTrack-plan"
        ) { r in
            if case .failure = r { plan.error = "行程文件未能保存" }
        }
        .alert("请检查", isPresented: Binding(get: { plan.error != nil }, set: { if !$0 { plan.error = nil } })) {
            Button("好") { plan.error = nil }
        } message: {
            Text(plan.error ?? "")
        }
        .confirmationDialog("归档后可在左侧重新打开", isPresented: $askArchive) {
            Button("归档旅行") { plan.perform("已归档") { try plan.store.archive(plan.tripID, archived: true) } }
            Button("取消", role: .cancel) {}
        }
        .onChange(of: phase) { _, value in if value == .active { plan.perform {} } }
        .onChange(of: plan.section) { _, _ in
            atlas.resetSearch()
            atlas.resetRoute()
        }
        .onChange(of: plan.tripID, initial: true) { _, id in
            atlas.resetSearch()
            if !offlinePreview && !id.isEmpty {
                do { try plan.store.saveMeta("ui.activeTrip", id) } catch { plan.error = "未能更新 Agent 的当前旅行" }
            }
        }
        .onChange(of: plan.dayID) { _, id in
            if let live = plan.live, live.dayID != id { live.dayID = id }
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("TripTrackRestored"))) { _ in plan.perform {} }
    }
    private func navButton(_ section: SectionID, _ index: Int) -> some View {
        let selected = plan.section.parent == section
        let label = section == .calendar ? "记录" : section.rawValue
        return Button {
            plan.perform { plan.section = section }
        } label: {
            if collapsed {
                RailIcon(symbol: section.icon, selected: selected)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: section.icon).font(.system(size: 16, weight: selected ? .semibold : .regular))
                        .frame(width: 22)
                    Text(label).font(.system(size: 14, weight: selected ? .semibold : .regular))
                    Spacer()
                    if section == .proposals && !plan.pending.isEmpty {
                        Text("\(plan.pending.count)").font(.caption.bold()).foregroundStyle(Color.lagoon).padding(
                            .horizontal, 6
                        ).padding(.vertical, 2).background(Color.tide, in: Capsule())
                    }
                }.padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                    .foregroundStyle(selected ? Color.lagoon : Color.ink)
                    .background(selected ? Color.tide : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
        }
        .disabled(plan.trip == nil).help(label + "  ⌘\(index)").accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .keyboardShortcut(KeyEquivalent(Character(String(index))))
    }

    private var tripList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(plan.trips) { trip in
                    let selected = plan.tripID == trip.id
                    Button {
                        choosingTrip = false
                        plan.switchTo(trip)
                    } label: {
                        HStack(spacing: 7) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(trip.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text(trip.startDate ?? "日期待定").font(.caption).monospacedDigit().foregroundStyle(
                                    Color.slate)
                            }
                            Spacer(minLength: 0)
                            if trip.status == "archived" { Image(systemName: "archivebox").font(.caption) }
                            if selected {
                                Image(systemName: "checkmark").font(.callout.bold()).foregroundStyle(Color.lagoon)
                            }
                        }.padding(10).background(
                            selected ? (collapsed ? Color.tide : Color.paper) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10)
                        ).contentShape(Rectangle())
                    }.help(trip.name).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private var tripPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("我的旅行").font(.headline).padding(.horizontal, 10).padding(.vertical, 4)
            if !plan.trips.isEmpty {
                tripList.frame(height: min(CGFloat(plan.trips.count) * 62, 330))
                Divider()
            }
            Button {
                choosingTrip = false
                plan.newTrip = true
            } label: {
                HStack(spacing: 8) {
                    Label("新建旅行", systemImage: "plus")
                    Spacer()
                    Text("⌘N").foregroundStyle(Color.slate)
                }.foregroundStyle(Color.lagoon).padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
            }.accessibilityLabel("新建旅行")
        }
        .padding(10).frame(width: 264).buttonStyle(.plain)
    }

    private var separator: some View {
        Divider().frame(width: collapsed ? 24 : nil).padding(.vertical, collapsed ? 12 : 16)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                if !collapsed {
                    Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().frame(width: 34, height: 34)
                    Text("TripTrack").font(.system(size: 17, weight: .bold, design: .rounded)).lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()
                }
                Button {
                    choosingTrip = false
                    collapsed.toggle()
                } label: {
                    if collapsed {
                        RailIcon(symbol: "sidebar.left", secondary: true)
                    } else {
                        Image(systemName: "sidebar.left").font(.system(size: 16)).frame(width: 25, height: 34)
                            .foregroundStyle(Color.slate)
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .control]).help(collapsed ? "展开侧栏" : "收起侧栏")
                .accessibilityLabel(collapsed ? "展开侧栏" : "收起侧栏")
            }.frame(height: 68)
            VStack(spacing: 4) {
                ForEach(Array(SectionID.sidebar.enumerated()), id: \.element.id) { index, section in
                    navButton(section, index + 1)
                }
            }
            separator
            if collapsed {
                Button {
                    choosingTrip.toggle()
                } label: {
                    RailIcon(symbol: "suitcase", selected: choosingTrip)
                }
                .help("切换或新建旅行").accessibilityLabel("我的旅行")
                .popover(isPresented: $choosingTrip, arrowEdge: .trailing) { tripPicker }
                Spacer()
            } else {
                HStack {
                    Text("我的旅行").font(.subheadline.weight(.semibold)).foregroundStyle(Color.slate)
                    Spacer()
                    Button {
                        plan.newTrip = true
                    } label: {
                        Image(systemName: "plus").frame(width: 23, height: 24)
                    }.help("新建旅行  ⌘N").accessibilityLabel("新建旅行")
                }.padding(.leading, 10)
                tripList.padding(.top, 8)
            }
            if !collapsed { Divider().padding(.vertical, 12) }
            VStack(spacing: collapsed ? 4 : 0) {
                Button {
                    showSync = true
                    plan.live?.refreshLocal()
                } label: {
                    utility("同步与备份", "arrow.triangle.2.circlepath")
                }.disabled(plan.trip == nil).help("同步与备份").accessibilityLabel("同步与备份")
                Button {
                    preferences = true
                } label: {
                    utility("设置", "gearshape")
                }.keyboardShortcut(",").help("设置").accessibilityLabel("设置")
            }.padding(.bottom, 12)
        }
        .buttonStyle(.plain).padding(.horizontal, 12).frame(width: collapsed ? 64 : 196)
        .background(Color.rail).onChange(of: plan.newTrip) { _, open in if open { choosingTrip = false } }
    }

    @ViewBuilder private func utility(_ title: String, _ symbol: String) -> some View {
        if collapsed {
            RailIcon(symbol: symbol, secondary: true)
        } else {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 22)
                Text(title)
                Spacer()
            }.padding(.horizontal, 10).frame(height: 38).contentShape(Rectangle())
        }
    }
    private func switcher(_ a: SectionID, _ b: SectionID, _ left: String, _ right: String) -> some View {
        Picker("视图", selection: $plan.section) {
            Text(left).tag(a)
            Text(right).tag(b)
        }
        .labelsHidden().pickerStyle(.segmented).fixedSize()
    }
    func header(_ trip: Trip) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(trip.name).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                    if trip.status == "archived" { Text("已归档").pill(.ember) }
                    if demo { Text("示例").pill() }
                }
                HStack(spacing: 10) {
                    Text(
                        trip.startDate.map { String($0.suffix(5)) + " – " + String((trip.endDate ?? "").suffix(5)) }
                            ?? "日期待定")
                    Text(plan.cities.map(\.name).joined(separator: " → ")).lineLimit(1)
                    Text("\(plan.days.count) 天").fixedSize()
                    Label("\(plan.members.count)", systemImage: "person.2").fixedSize()
                }.font(.subheadline).foregroundStyle(Color.slate)
            }
            Spacer(minLength: 6)
            if [.plan, .journey].contains(plan.section) {
                switcher(.plan, .journey, "规划", "实际")
            } else if plan.section.parent == .calendar {
                Picker("记录视图", selection: $plan.section) {
                    Text("日历").tag(SectionID.calendar)
                    Text("图文").tag(SectionID.journal)
                    Text("账本").tag(SectionID.ledger)
                    Text("预订").tag(SectionID.bookings)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            } else if plan.section.parent == .proposals {
                Picker("方案视图", selection: $plan.section) {
                    Text("预览").tag(SectionID.proposals)
                    Text("逐项审核").tag(SectionID.review)
                    Text("素材").tag(SectionID.source)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Divider().frame(height: 21)
            Button {
                plan.editingTrip = true
            } label: {
                Image(systemName: "square.and.pencil").frame(width: 26, height: 30)
            }
            .buttonStyle(.plain).font(.system(size: 16)).help("编辑旅行").accessibilityLabel("编辑旅行")
            Menu {
                Button("导出离线行程单…") { exportPlan(trip) }.disabled(plan.days.isEmpty)
                Button("导出手机行程…") {
                    do {
                        phoneFile = TripFileDocument(try TravelFile.wrap(plan.store.plan(trip.id)))
                        phoneExport = true
                    } catch { plan.error = "无法导出手机行程" }
                }
                if trip.status == "archived" {
                    Button("取消归档") { plan.perform("恢复规划") { try plan.store.archive(trip.id, archived: false) } }
                } else {
                    Button("归档旅行") { askArchive = true }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("导出与归档")
        }.padding(.horizontal, 22).frame(height: 68).background(Color.paper)
    }
    private func exportPlan(_ trip: Trip) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "TripTrack-" + (trip.startDate ?? "行程") + ".html"
        panel.title = "离线行程单"
        panel.message = "包含日期、地点、路线链接和已确认的航班、高铁时刻，含尚未排入路线的车次和航班。不含订单编号或附件。"
        let notes = NSButton(checkboxWithTitle: "包含每一站的个人备注", target: nil, action: nil)
        notes.state = .off
        notes.sizeToFit()
        panel.accessoryView = notes
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let page = try TravelSheet.render(store: plan.store, trip: trip, includeNotes: notes.state == .on) {
                atlas.cached(Pair(a: $0, b: $1, mode: $2, city: $3))?.leg
            }
            try page.write(to: url, atomically: true, encoding: .utf8)
            plan.toast("离线行程单已保存")
        } catch { plan.error = "未能导出行程单，请检查保存位置和旅行内容。" }
    }
}

struct Materials: View {
    @ObservedObject var plan: Planner
    @State private var importing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("素材箱").font(.title2.bold())
                Spacer()
                Button("打开目录") { NSWorkspace.shared.open(plan.store.inbox) }
                Button("导入素材") { importing = true }.buttonStyle(Primary())
            }
            if plan.materials.isEmpty {
                Spacer()
                EmptyPanel(icon: "tray", title: "暂无素材", hint: "支持文字、截图、PDF 和邮件。")
            } else {
                List(plan.materials, id: \.self) { file in
                    HStack {
                        Label(file.lastPathComponent, systemImage: "doc.text").lineLimit(1)
                        Spacer()
                        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        Button("移到已处理") { plan.perform("素材已归档") { try plan.store.markProcessed(file) } }
                    }.padding(.vertical, 7)
                }
            }
            Spacer()
        }.padding(25).fileImporter(
            isPresented: $importing, allowedContentTypes: [.text, .image, .pdf, .data], allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let files):
                for url in files {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    if !plan.perform(
                        "已加入素材箱",
                        {
                            try plan.store.importMaterial(url)
                            return
                        })
                    {
                        break
                    }
                }
            case .failure: plan.error = "未能导入素材"
            }
        }
    }
}

private struct RailIcon: View {
    let symbol: String
    var selected = false
    var secondary = false
    @State private var hovering = false

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: 17, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? Color.lagoon : (secondary && !hovering ? Color.slate : Color.ink))
            .frame(width: 40, height: 40)
            .background(
                selected ? Color.tide : (hovering ? Color.ink.opacity(0.07) : Color.clear),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
