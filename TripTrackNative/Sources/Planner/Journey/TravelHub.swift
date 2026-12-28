import SwiftUI
import TripCore
import UniformTypeIdentifiers

struct TravelHub: View {
    @StateObject var model: TravelModel
    @State private var importing = false
    @State private var exporting = false
    @State private var document: TripFileDocument?
    @State private var choice = 0
    @State private var adding = false
    @State private var more = false
    #if os(iOS)
        private static var defaultPose: DayPose {
            DayPose.startup(
                UserDefaults.standard.string(forKey: "day.defaultView"),
                legacyMap: UserDefaults.standard.object(forKey: "day.openMap") as? Bool)
        }
        private var initialPose: DayPose { Self.defaultPose }
        @State private var pose: DayPose = TravelHub.defaultPose
        @State private var pending: StopPrompt?
        @State private var keepRecords = true
        @State private var tripsOpen = false
        @State private var archiveOpen = false
        @State private var undoTarget: HistoryAction?
        @State private var undoText = ""
        private var dayPage: Bool { choice == 0 && model.state != nil }
    #endif
    private let desktopTab: Int
    #if os(macOS)
        init(model: TravelModel, desktopTab: Int) {
            self.desktopTab = desktopTab
            _model = StateObject(wrappedValue: model)
        }
    #endif
    init(store: Store, trip: String? = nil) {
        desktopTab = 0
        _model = StateObject(wrappedValue: TravelModel(store: store, desktop: trip != nil, trip: trip))
    }
    var body: some View {
        VStack(spacing: 0) {
            #if os(iOS)
                if model.state != nil && choice != 4 && (!dayPage || pose == .map) {
                    top.padding(.horizontal, 12)
                    if !dayPage { Divider() }
                }
            #endif
            if model.state == nil {
                Spacer()
                Image(systemName: "map.fill").font(.system(size: 42)).foregroundStyle(.teal)
                Text("导入旅行").font(.title.bold()).padding(.top)
                Spacer().frame(height: 20)
                Button("从 NJUBox 下载") { more = true }.buttonStyle(.borderedProminent)
                Button("导入行程文件") { importing = true }.padding(.top, 12)
                #if os(iOS)
                    if !model.plans.isEmpty { Button("归档与最近删除") { archiveOpen = true }.padding(.top) }
                #endif
                Button("查看关西七日示例") { model.action { try model.demo() } }.padding()
                Spacer()
            } else {
                Group {
                    switch model.desktop ? desktopTab : choice {
                    case 1: PlaceChoice(model: model, embedded: true)
                    #if os(iOS)
                        case 3: TravelRecords(model: model).id(model.state?.plan.id)
                        case 4: PersonalPage(model: model, sync: { more = true }, importFile: { importing = true })
                    #else
                        case 2: if let state = model.state { RecordCalendar(model: model, state: state) }
                        case 3: JournalView(model: model)
                        case 4: LedgerView(model: model)
                    #endif
                    default:
                        #if os(iOS)
                            PocketDay(model: model, pose: $pose, adding: $adding) { action in
                                keepRecords = true
                                pending = action
                            }
                        #else
                            ExecutionView(model: model)
                        #endif
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 8)
                #if os(iOS)
                    if !dayPage, let text = model.toast { status(text) }
                #else
                    if let text = model.toast { status(text) }
                #endif
                #if os(iOS)
                    if !dayPage {
                        Divider()
                        bottom
                    }
                #endif
            }
        }
        #if os(iOS)
            .overlay(alignment: .bottom) {
                if dayPage && pose != .focus { bottom }
            }
            .overlay(alignment: .bottom) {
                if dayPage, let text = model.toast {
                    status(text)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.leading, pose != .map && model.historyAction != nil ? 68 : 14)
                    .padding(.trailing, 14)
                    .padding(.bottom, pose == .focus ? 8 : 68)
                    .allowsHitTesting(model.completion != nil)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if dayPage, pose != .map, let action = model.historyAction {
                    undoControl(action)
                    .frame(width: 46, height: 46)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.secondary.opacity(0.24), lineWidth: 0.7).allowsHitTesting(false))
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                    .padding(.leading, 12).padding(.bottom, compact ? 68 : 8)
                }
            }
            .alert(
                "恢复上一步？", isPresented: Binding(get: { undoTarget != nil }, set: { if !$0 { undoTarget = nil } }),
                presenting: undoTarget
            ) { target in
                Button("取消", role: .cancel) {}
                Button("确认恢复") { model.undoLatest(target) }
            } message: { _ in
                Text(undoText)
            }
            .sheet(isPresented: $archiveOpen) {
                NavigationStack { TripArchive(model: model).toolbar { Button("完成") { archiveOpen = false } } }
            }
            .onChange(of: model.state?.plan.id) { _, id in
                if id == nil {
                    choice = 0
                    tripsOpen = false
                }
            }
            .allowsHitTesting(!tripsOpen)
            .accessibilityHidden(tripsOpen)
            .overlay(alignment: .leading) {
                if model.state != nil && choice != 4 {
                    TripDrawer(model: model, open: $tripsOpen) { plan in
                        do {
                            if plan.id != model.state?.plan.id {
                                try model.select(plan)
                                model.toast = nil
                                model.completion = nil
                            }
                            choice = 0
                            pose = initialPose
                        } catch { model.fail(error) }
                    }
                }
            }
            .allowsHitTesting(pending == nil)
            .accessibilityHidden(pending != nil)
            .overlay {
                if let pending, let state = model.state {
                    confirmation(pending, state)
                }
            }
            .onChange(of: choice) { _, _ in pose = initialPose }
            .onChange(of: model.dayID) { _, _ in pose = initialPose }
            .tint(.mintBlue)
        #else
            .tint(.teal)
        #endif
        #if os(macOS)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                model.refreshLocal()
            }
        #endif
        .sheet(isPresented: $adding) { PlaceChoice(model: model) }
        .sheet(item: $model.noteDraft) { d in NoteForm(model: model, draft: d) }
        .sheet(item: $model.billDraft) { draft in BillForm(model: model, draft: draft) }
        .sheet(isPresented: $more) { SyncPanel(model: model) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            do {
                let u = try r.get()
                let scoped = u.startAccessingSecurityScopedResource()
                defer { if scoped { u.stopAccessingSecurityScopedResource() } }
                try require(
                    (try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 64 * 1024 * 1024, "文件过大")
                try model.importPlan(Data(contentsOf: u))
                choice = 0
            } catch { model.fail(error) }
        }
        .fileExporter(
            isPresented: $exporting, document: document, contentType: .json, defaultFilename: "TripTrack-plan"
        ) { r in
            if case .failure(let e) = r { model.fail(e) }
        }
        .alert("请检查", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("好") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }
    private func status(_ text: String) -> some View {
        HStack(spacing: 12) {
            Text(text).lineLimit(2)
            Spacer(minLength: 0)
            if let stop = model.completion {
                Button("记账") { model.billDraft = BillDraft(stop: stop.id) }.fixedSize()
                Button("写记录") { model.noteDraft = NoteDraft(stop: stop.id) }.fixedSize()
            }
        }.padding(.horizontal, 14).frame(minHeight: 46).background(.teal.opacity(0.1))
    }
    #if os(iOS)
        private var compact: Bool { dayPage && (pose == .history || pose == .overview) }
        private var bottom: some View {
            HStack(spacing: 0) {
                tab(0, "行程", "point.topleft.down.to.point.bottomright.curvepath")
                tab(1, "想去", "bookmark")
                tab(3, "记录", "book")
                tab(4, "个人", "person.crop.circle")
            }.padding(.vertical, compact ? 4 : 7)
                .frame(maxWidth: compact ? 256 : nil)
                .background {
                    if compact {
                        Capsule().fill(.thickMaterial)
                    } else {
                        Rectangle().fill(.bar).ignoresSafeArea(edges: .bottom)
                    }
                }.frame(maxWidth: .infinity)
        }
        private func confirmation(_ action: StopPrompt, _ state: TravelState) -> some View {
            let item = action.item
            let after = model.rows.first { row in
                row.id != item.id && (state.visit(row.id) == nil || state.visit(row.id)?.state == .arrived)
            }
            return ZStack {
                Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { pending = nil }
                StopConfirmation(
                    title: (action.deleting ? "删除" : "跳过") + item.title + "？", deleting: action.deleting,
                    counts: state.impact(item).label,
                    skipHint: after.map { "保留原计划，下一站改为" + $0.title + "。" } ?? "保留原计划，之后可以撤销。",
                    keep: $keepRecords, cancel: { pending = nil },
                    confirm: {
                        pending = nil
                        if action.deleting {
                            model.action("已删除途经点") { try model.store.removeStop(state, item, keepRecords: keepRecords) }
                        } else {
                            model.mark(item, .skipped)
                        }
                    }
                ).padding(.horizontal, 24)
            }
        }
    #endif
    #if os(iOS)
        private func undoControl(_ action: HistoryAction) -> some View {
            UndoControl(title: action.title) {
                guard let state = model.state else { return }
                do {
                    undoText = try action.preview(in: state)
                    undoTarget = action
                } catch { model.fail(error) }
            }
        }
        private var top: some View {
            ZStack(alignment: .leading) {
                Text(model.state?.plan.trip.name ?? "TripTrack")
                    .font(.headline).lineLimit(1).padding(.horizontal, 48)
                    .frame(maxWidth: .infinity, alignment: .center)
                Button {
                    withAnimation(.snappy) { tripsOpen = true }
                } label: {
                    Image(systemName: "sidebar.left").font(.title3).frame(width: 44, height: 44).contentShape(
                        Rectangle())
                }.accessibilityLabel("我的旅行")
            }.overlay(alignment: .trailing) {
                if dayPage, pose == .map, let action = model.historyAction {
                    undoControl(action).frame(width: 44, height: 44)
                }
            }
        }
    #endif
    func exportPlan() {
        guard let plan = model.state?.plan else { return }
        do {
            document = TripFileDocument(try TravelFile.wrap(plan))
            exporting = true
        } catch { model.fail(error) }
    }
    func tab(_ index: Int, _ title: String, _ icon: String) -> some View {
        Button {
            choice = index
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium))
                #if os(iOS)
                    if !compact { Text(title).font(.caption) }
                #else
                    Text(title).font(.caption)
                #endif
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()).foregroundStyle(
                choice == index ? Color.teal : Color.secondary)
        }.buttonStyle(.plain).accessibilityLabel(title)
    }
}

#if os(iOS)
    // Keep the accessibility frame on the actual button. During a change of the
    // confirmation overlay SwiftUI may otherwise report the entire screen as Undo.
    private struct UndoControl: UIViewRepresentable {
        var title: String
        var onPress: () -> Void

        func makeUIView(context: Context) -> UIButton {
            let button = UIButton(type: .system)
            let config = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
            button.setImage(UIImage(systemName: "arrow.counterclockwise", withConfiguration: config), for: .normal)
            button.tintColor = .label
            button.accessibilityIdentifier = "trip.undo"
            button.accessibilityHint = "先查看恢复内容"
            button.addTarget(context.coordinator, action: #selector(Coordinator.undo), for: .touchUpInside)
            return button
        }
        func updateUIView(_ button: UIButton, context: Context) {
            button.accessibilityLabel = title
            context.coordinator.onPress = onPress
        }
        func makeCoordinator() -> Coordinator { Coordinator() }
        final class Coordinator: NSObject {
            var onPress: (() -> Void)?
            @objc func undo() { onPress?() }
        }
    }
#endif
