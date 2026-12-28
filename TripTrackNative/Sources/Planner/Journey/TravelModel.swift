import SwiftUI
import TripCore
import UniformTypeIdentifiers

@MainActor final class TravelModel: ObservableObject {
    let store: Store
    let desktop: Bool
    @Published var state: TravelState?
    @Published var favorites: [Place] = []
    @Published var historyAction: HistoryAction?
    @Published var shelf: [String: TripShelf] = [:]
    var visiblePlans: [PublishedPlan] {
        plans.filter { (shelf[$0.id] ?? .active) == .active }.sorted(by: PublishedPlan.newestFirst)
    }
    @Published var plans: [PublishedPlan] = []
    @Published var dayID = ""
    @Published var error: String?
    @Published var toast: String?
    @Published var completion: FieldStop?
    @Published var noteDraft: NoteDraft?
    @Published var billDraft: BillDraft?
    @Published var syncing = false
    @Published private var selectedSyncFailed = false
    var failedSync: Bool {
        get { selectedSyncFailed }
        set {
            guard let plan = state?.plan else { return }
            do { try setSyncFailed(newValue, for: plan) } catch { fail(error) }
        }
    }
    func setSyncFailed(_ failed: Bool, for plan: PublishedPlan) throws {
        if state?.plan.id == plan.id, state?.plan.generation == plan.generation {
            selectedSyncFailed = failed
        }
        try store.setSyncFailed(failed, for: plan)
    }
    #if os(macOS)
        private var watcher: JournalWatcher?
        func refreshLocal() {
            guard desktop, !syncing, let trip = state?.plan.id,
                noteDraft == nil, billDraft == nil
            else { return }
            do { try select(store.plan(trip)) } catch { fail(error) }
        }
    #endif
    var session: NJUCloud?
    func cloud() throws -> NJUCloud {
        if let session { return session }
        let c = try NJUCloud(token: LibrarySecret.read())
        session = c
        return c
    }
    @Published private var report: SyncReport?
    private var own = 0
    var syncLabel: String {
        guard let state else { return "同步" }
        if !state.conflicts.isEmpty { return "冲突 \(state.conflicts.count)" }
        if failedSync { return "同步失败" }
        guard let report, report.uploaded >= own else { return "本机待同步" }
        if !desktop && own > report.accepted { return "已上传" }
        if !store.retained(state).isEmpty { return "照片待归档" }
        return desktop ? "已同步" : "Mac 已确认"
    }
    private var timer: Task<Void, Never>?
    var day: Day? { state?.plan.days.first { $0.id == dayID } }
    var rows: [FieldStop] { state?.itinerary(dayID) ?? [] }
    var next: FieldStop? {
        rows.first {
            let v = state?.visit($0.id)
            return v == nil || v?.state == .arrived
        }
    }
    init(store: Store, desktop: Bool, trip: String? = nil) {
        self.store = store
        self.desktop = desktop
        do {
            if let trip {
                try select(store.plan(trip))
                #if os(macOS)
                    watcher = JournalWatcher(directory: store.directory) { [weak self] in self?.refreshLocal() }
                #endif
            } else {
                plans = try store.localPlans()
                shelf = try store.shelf()
                let last = try store.meta("selectedTrip", String.self)
                if let p = visiblePlans.first(where: { $0.id == last }) ?? visiblePlans.first { try select(p) }
            }
        } catch { fail(error) }
    }
    func select(_ plan: PublishedPlan) throws {
        let changed = plan.id != state?.plan.id
        let failed = try store.syncFailed(for: plan)
        state = try store.state(plan)
        selectedSyncFailed = failed
        if let state { historyAction = try store.undoHint(state) }
        let id = try store.deviceID
        own = state?.clock[id] ?? 0
        report = try store.meta("report/" + plan.id, SyncReport.self)
        if changed || day == nil {
            toast = nil
            timer?.cancel()
            dayID = plan.localDay()?.id ?? ""
            completion = nil
        }
        if !desktop {
            if let status = shelf[plan.id], status != .active {
                try store.classify(plan.id, as: .active)
                shelf = try store.shelf()
            }
            try store.saveMeta("selectedTrip", plan.id)
            plans = try store.localPlans()
        }
        favorites = try store.favorites(desktop ? [plan] : plans)
    }
    func move(_ item: FieldStop, to day: TripCore.Day?, index: Int) {
        guard let before = state else { return }
        let message =
            day.map {
                $0.id == item.day
                    ? "已调整顺序" : "已移动至 " + String($0.date.suffix(5)).replacingOccurrences(of: "-", with: "/")
            } ?? "已移回想去"
        if action(
            message,
            {
                if let day {
                    try store.moveStop(before, item, day: day.id, index: index)
                } else {
                    try store.park(before, item)
                }
            })
        {
            dayID = day?.id ?? item.day

        }
    }
    func undoLatest(_ action: HistoryAction) {
        guard let state, historyAction?.id == action.id else {
            error = "操作已变化，请重新查看"
            return
        }
        if self.action("已撤销", { try store.undo(state, action: action) }), let day = action.returnDay { dayID = day }
    }
    func classify(_ target: PublishedPlan, as choice: TripShelf) {
        do {
            try store.classify(target.id, as: choice)
            shelf = try store.shelf()
            if choice == .active && state == nil {
                try select(target)
            } else if target.id == state?.plan.id && choice != .active {
                if let next = visiblePlans.first {
                    try select(next)
                } else {
                    state = nil
                    dayID = ""
                    completion = nil
                    historyAction = nil
                    toast = nil
                }
            }
            notify(choice == .trash ? "已移到最近删除" : choice == .archived ? "已归档" : "已恢复")
        } catch { fail(error) }
    }
    func notify(_ s: String, _ item: FieldStop? = nil) {
        timer?.cancel()
        toast = s
        completion = item
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            if !Task.isCancelled {
                self?.toast = nil
                self?.completion = nil
            }
        }
    }
    func fail(_ e: Error) { error = (e as? TripError)?.errorDescription ?? "操作失败，已保留本机数据。请检查文件或网络后重试。" }
    @discardableResult func action(_ msg: String = "已存到本机", _ work: () throws -> Void) -> Bool {
        do {
            try work()
            if let p = state?.plan { try select(p) }
            notify(msg)
            return true
        } catch {
            fail(error)
            return false
        }
    }
    func mark(_ item: FieldStop, _ status: Visit.Status?, reason: String = "") {
        guard let state else { return }
        if action(status == nil ? "已撤销" : "已保存到本机", { try store.mark(state, item, status, reason: reason) }),
            status == .done
        {
            notify("已打卡", item)
        }
    }
    func importPlan(_ data: Data) throws {
        let plan = try TravelFile.read(data, PublishedPlan.self)
        try store.install(plan)
        try select(plan)
    }
    func demo() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let db = try Store(home: temp)
        let id = try db.makeSample()
        let days = try db.days(id)
        guard let url = Bundle.main.url(forResource: "kansai", withExtension: "json"),
            let entries = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]]
        else { throw TripError("没有示例文件") }
        for raw in entries {
            guard let n = raw["day"] as? Int, days.indices.contains(n - 1), let name = raw["name"] as? String else {
                continue
            }
            let place = try db.savePlace(
                trip: id, name: name, city: days[n - 1].city, category: raw["category"] as? String ?? "景点")
            try db.insert(trip: id, day: days[n - 1].id, place: place, duration: raw["duration"] as? Int ?? 60)
        }
        let p = try db.plan(id)
        try store.install(p)
        try select(p)
    }
}
struct TripFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
