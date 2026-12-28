import AppKit
import SwiftUI
import TripCore

private struct WorkspaceCommands: Commands {
    @FocusedObject private var planner: Planner?

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建旅行") { planner?.newTrip = true }.keyboardShortcut("n").disabled(planner == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("刷新旅行") {
                planner?.perform("已刷新") {}
            }.keyboardShortcut("r").disabled(planner == nil)
        }
    }
}

@main
struct TripTrackApp: App {
    private let plan: Planner?
    private let demo: Bool
    private let issue: String?
    private let sampleRoot: URL
    #if TRIPTRACK_SPARKLE
        private let updates: MacUpdates?
    #endif
    @Environment(\.openWindow) private var openWindow
    init() {
        let args = CommandLine.arguments
        if args.contains("--check-amap") { AMapCheck.run() }
        let example = args.contains("--demo") || args.contains("--prepare-demo")
        let fieldTest = args.contains("--field-test")
        demo = example || fieldTest
        #if TRIPTRACK_SPARKLE
            updates = MacUpdates(arguments: args)
        #endif
        let base =
            Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.bundleURL.deletingLastPathComponent()
            : URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build")
        sampleRoot = base.appendingPathComponent("KansaiDemo")
        do {
            #if DEBUG
                if args.contains("--render-fixture") {
                    try Self.renderFixture(base: base)
                    exit(0)
                }
            #endif
            let dir =
                fieldTest
                ? base.appendingPathComponent("FieldTest")
                : (example ? base.appendingPathComponent("KansaiDemo") : Store.defaultHome)
            let store = try Store(home: dir)
            if example { try store.makeSample() }
            if args.contains("--prepare-demo") {
                print("Demo store ready")
                exit(0)
            }
            let model = try Planner(store: store)
            if fieldTest { model.section = .journey }
            if example && !model.pending.isEmpty { model.section = .proposals }
            plan = model
            issue = nil
        } catch {
            if args.contains("--prepare-demo") || args.contains("--render-fixture") {
                print("Could not prepare isolated sample: \(error.localizedDescription)")
                exit(1)
            }
            plan = nil
            issue = (error as? TripError)?.errorDescription ?? "无法打开本地旅行库，请检查存储空间与目录权限。"
        }
    }
    var body: some Scene {
        Window("TripTrack", id: "planner") {
            if let plan {
                Workspace(plan: plan, demo: demo).environment(\.locale, Locale(identifier: "zh_Hans_CN"))
            } else {
                Text(issue ?? "启动失败").padding(36)
            }
        }
        .defaultSize(width: 1280, height: 815)
        .windowResizability(.contentMinSize)
        .commands {
            WorkspaceCommands()
            #if TRIPTRACK_SPARKLE
                CommandGroup(after: .appInfo) {
                    if let updates { UpdateMenu(updates: updates) }
                }
            #endif
            CommandGroup(replacing: .help) {
                Button("浏览关西七日示例") { openWindow(id: "sample") }
                Button("旅行资料目录") { if let plan { NSWorkspace.shared.open(plan.store.directory) } }
            }
        }
        Window("TripTrack · 示例", id: "sample") {
            SampleWindow(root: sampleRoot)
        }.defaultSize(width: 1280, height: 815).windowResizability(.contentMinSize)
    }

    #if DEBUG
        @MainActor static func renderFixture(base: URL) throws {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? fm.removeItem(at: root) }
            let store = try Store(home: root)
            if let icon = NSImage(
                contentsOf: base.appendingPathComponent("TripTrack.app/Contents/Resources/TripTrack.icns"))
            {
                NSApplication.shared.applicationIconImage = icon
            }
            let trip = try store.makeSample()
            let days = try store.days(trip)
            let batch = try store.createBatch(trip: trip, source: "Japan Guide · 关西 7 日")
            let file = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Fixtures/kansai.json")
            let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [[String: Any]]
            let proposals = try raw.map { original -> Proposal in
                var dict = original
                let d = dict.removeValue(forKey: "day") as! Int
                dict["dayId"] = days[d - 1].id
                return try Proposal.decode(JSONSerialization.data(withJSONObject: dict))
            }
            _ = try store.propose(batch: batch, proposals: proposals)
            try store.submit(batch: batch, request: "fixture")
            let state = try Planner(store: store)
            let out = base.appendingPathComponent("Previews")
            try fm.createDirectory(at: out, withIntermediateDirectories: true)
            func render<V: View>(_ view: V, _ w: Int, _ h: Int, _ name: String, dark: Bool = false) throws {
                let hosted = NSHostingView(
                    rootView: view.frame(width: CGFloat(w), height: CGFloat(h)).background(Color.paper)
                        .environment(\.locale, Locale(identifier: "zh_Hans_CN")).environment(
                            \.colorScheme, dark ? .dark : .light))
                hosted.frame = NSRect(x: 0, y: 0, width: w, height: h)
                let window = NSWindow(
                    contentRect: hosted.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = hosted
                hosted.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.16))
                hosted.layoutSubtreeIfNeeded()
                guard
                    let rep = NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
                else {
                    throw TripError("预览不可用")
                }
                hosted.cacheDisplay(in: hosted.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]) else { throw TripError("无法导出预览") }
                try png.write(to: out.appendingPathComponent(name + ".png"))
            }
            state.section = .review
            try render(Workspace(plan: state, offlinePreview: true, demo: true), 1280, 810, "review")
            try store.decide(state.pending.map { Decision($0.id) }, preview: state.pending)
            try state.refresh()
            if let trip = state.trip {
                try TravelSheet.render(store: store, trip: trip).write(
                    to: out.appendingPathComponent("Kansai.html"), atomically: true, encoding: .utf8)
            }
            state.section = .plan
            try render(Workspace(plan: state, offlinePreview: true, demo: true), 1280, 810, "planner")
            let sampleOrder = try Proposal.decode(
                Data(
                    #"{"kind":"booking","category":"hotel","name":"京都住宿 · 示例","start":"2027-04-05T19:00:00+09:00","end":"2027-04-08T09:00:00+09:00","origin":{"name":"东山旅馆","city":"京都"},"schedule":true}"#
                        .utf8))
            let planBatch = try store.submitPlan(
                trip: trip, title: "东山散步 · 含住宿", request: "sample-preview", items: [sampleOrder])
            try state.refresh()
            state.section = .proposals
            try render(Workspace(plan: state, offlinePreview: true, demo: true), 1280, 810, "proposals")
            let orderItems = try store.items(planBatch.id)
            try store.adopt(store.preview(orderItems.map { Decision($0.id) }, items: orderItems))
            try state.refresh()
            state.section = .bookings
            try render(Workspace(plan: state, offlinePreview: true, demo: true), 1280, 810, "bookings")
            let snap = try store.plan(trip)
            let spot = snap.stops[0]
            let member = snap.members[0].id
            try store.mark(store.state(snap), store.state(snap).itinerary(spot.dayId)[0], .done)
            try store.record(
                store.state(snap),
                bill: Bill(amount: 500, currency: "JPY", payer: member, category: "门票", shares: [member: 500]),
                day: spot.dayId, station: spot.id)
            try store.writeNote(
                store.state(snap), note: JournalNote(text: "山门刚开，街上还没有多少人。", rating: 5), day: spot.dayId,
                station: spot.id)
            let example = base.appendingPathComponent("FieldTest/sample.png")
            if fm.fileExists(atPath: example.path) {
                let photo = try Photo.inspect(example)
                try store.hold(example, photo: photo)
                try photo.cache(example, in: store.cacheRoot)
                try store.writeNote(
                    store.state(snap), note: JournalNote(text: "沿着石板路向下走，转角可以望见八坂塔。", rating: 4, photos: [photo]),
                    day: days[0].id, station: snap.stops[1].id)
            }
            try state.refresh()
            state.live?.dayID = spot.dayId
            for section in [
                SectionID.plan, .calendar, .journal, .ledger, .favorites, .bookings, .journey, .proposals, .source,
                .review,
            ] {
                state.section = section
                try render(Workspace(plan: state, offlinePreview: true, demo: true), 1024, 656, "mac-" + section.id)
            }
            state.section = .calendar
            for dark in [false, true] {
                try render(
                    Workspace(plan: state, offlinePreview: true, demo: true, collapsed: true),
                    1024, 656, dark ? "rail-dark" : "rail-light", dark: dark)
            }
            if let live = state.live {
                try render(NoteForm(model: live, draft: NoteDraft(stop: spot.id)), 510, 548, "mac-note")
                try render(BillForm(model: live, draft: BillDraft(stop: spot.id)), 445, 545, "mac-bill")
                try render(SyncPanel(model: live), 520, 640, "mac-sync")
            }
            try render(TripForm(plan: state, editing: true), 590, 500, "mac-trip")
            try render(StopForm(plan: state, item: spot), 450, 440, "mac-stop")
            try render(DesktopPreferences(theme: .constant("system"), plan: state), 490, 480, "mac-settings")
            try render(PlanningBrief(plan: state, atlas: Atlas()), 580, 540, "mac-brief")
            if CommandLine.arguments.contains("--render-field") {
                let field = try Store(home: base.appendingPathComponent("FieldTest"))
                let actual = try Planner(store: field)
                try require(actual.trip?.name == "南京 · 双端验收", "请先完成联调")
                for (section, name) in [(SectionID.journey, "field"), (.journal, "journal"), (.ledger, "ledger")] {
                    actual.section = section
                    try render(Workspace(plan: actual, offlinePreview: true, demo: true), 1160, 750, name)
                }
            }
            for w in [360, 390, 430] {
                let surface = PhoneSurface(
                    title: "京都", date: days[0].date, original: state.stops.compactMap { state.place($0.placeId) },
                    library: state.places, stops: state.stops)
                try render(surface, w, 822, "phone-\(w)")
            }
            print("Rendered Mac pages, sheets and 3 phone widths in an isolated fixture.")
        }
    #endif
}

struct SampleWindow: View {
    let root: URL
    @State private var data: Planner?
    @State private var error: String?
    var body: some View {
        Group {
            if let data {
                Workspace(plan: data, demo: true).environment(\.locale, Locale(identifier: "zh_Hans_CN"))
            } else if let error {
                Text(error).padding()
            } else {
                ProgressView()
            }
        }.task {
            guard data == nil else { return }
            do {
                let store = try Store(home: root)
                let id = try store.makeSample()
                if try store.batches(id).isEmpty,
                    let url = Bundle.main.url(forResource: "kansai", withExtension: "json")
                {
                    let dates = try store.days(id)
                    let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]] ?? []
                    let proposals = try raw.map { original -> Proposal in
                        var dict = original
                        guard let d = dict.removeValue(forKey: "day") as? Int, (1...dates.count).contains(d) else {
                            throw TripError("示例日期错误")
                        }
                        dict["dayId"] = dates[d - 1].id
                        return try Proposal.decode(JSONSerialization.data(withJSONObject: dict))
                    }
                    let batch = try store.createBatch(trip: id, source: "Japan Guide · 关西 7 日")
                    _ = try store.propose(batch: batch, proposals: proposals)
                    try store.submit(batch: batch, request: "kansai-public-guides-v1")
                }
                let model = try Planner(store: store)
                if !model.pending.isEmpty { model.section = .proposals }
                data = model
            } catch { self.error = "示例未能载入，请检查演示目录权限。" }
        }
    }
}
