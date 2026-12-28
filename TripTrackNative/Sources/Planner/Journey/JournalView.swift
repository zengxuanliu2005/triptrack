import PhotosUI
import SwiftUI
import TripCore
import UniformTypeIdentifiers

struct NoteDraft: Identifiable {
    let id = UUID()
    let stop: String?
    var existing: FieldEvent? = nil
}
private struct PickedFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("tt-pick-" + UUID().uuidString)
            try FileManager.default.copyItem(at: received.file, to: url)
            return PickedFile(url: url)
        }
    }
}
struct NoteForm: View {
    @ObservedObject var model: TravelModel
    let draft: NoteDraft
    @Environment(\.dismiss) var dismiss
    @State private var note = JournalNote()
    @State private var station = ""
    @State private var scope = "day"
    @State private var picks = [PhotosPickerItem]()
    @State private var files = [URL]()
    @State private var choosingFiles = false
    @State private var detach: Photo?
    @AppStorage("journal.offline") private var offlineDefault = false
    @AppStorage("journal.scope") private var scopeDefault = "day"
    @State private var offline = false
    @State private var busy = false
    @State private var status = ""
    @State private var initialized = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                Text(draft.existing == nil ? "写记录" : "编辑记录").font(.headline)
                Spacer()
                Button("保存") { Task { await save() } }.buttonStyle(.borderedProminent)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("范围", selection: $scope) {
                        Text("整趟旅行").tag("trip")
                        Text("当天").tag("day")
                        Text("地点").tag("stop")
                    }.pickerStyle(.segmented).disabled(draft.existing != nil)
                    if scope == "stop" {
                        Picker("关联地点", selection: $station) {
                            Text("请选择").tag("")
                            if !station.isEmpty, !model.rows.contains(where: { $0.id == station }),
                                let retained = model.state?.stop(station)
                            {
                                Text(retained.title).tag(station)
                            }
                            ForEach(model.rows) { s in Text(s.title).tag(s.id) }
                        }.disabled(draft.existing != nil)
                    }
                    HStack {
                        ForEach(1...5, id: \.self) { n in
                            Button {
                                note.rating = note.rating == n ? 0 : n
                            } label: {
                                Image(systemName: n <= note.rating ? "star.fill" : "star").font(.title2)
                                    .foregroundStyle(.orange)
                                    .frame(width: 36, height: 40)
                            }.buttonStyle(.plain).accessibilityLabel("\(n)星")
                        }
                    }
                    #if os(macOS)
                        TextEditor(text: $note.text).font(.body).scrollContentBackground(.hidden).padding(10).frame(
                            height: 118
                        ).background(Color.linen, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(alignment: .topLeading) {
                                if note.text.isEmpty {
                                    Text("写下旅途见闻").foregroundStyle(.secondary).padding(14).allowsHitTesting(false)
                                }
                            }
                    #else
                        TextField("写下旅途见闻", text: $note.text, axis: .vertical).lineLimit(4...10).textFieldStyle(
                            .roundedBorder)
                    #endif
                    if !note.photos.isEmpty {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(note.photos) { p in
                                    PhotoTile(asset: p, model: model).overlay(alignment: .topTrailing) {
                                        Button {
                                            detach = p
                                        } label: {
                                            Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                                .foregroundStyle(.white, .black.opacity(0.7)).font(.title3)
                                        }
                                        .buttonStyle(.plain).padding(3).accessibilityLabel("从记录移除")
                                    }
                                }
                            }
                        }
                    }
                    if note.photos.count < 100 {
                        PhotosPicker(
                            selection: $picks, maxSelectionCount: 100 - note.photos.count, matching: .images,
                            preferredItemEncoding: .current
                        ) {
                            Label(picks.isEmpty ? "从相册选择照片" : "已选 \(picks.count) 张", systemImage: "photo.on.rectangle")
                        }.buttonStyle(.bordered)
                    }
                    #if os(macOS)
                        Button("从文件选择照片…", systemImage: "folder") { choosingFiles = true }
                            .fileImporter(
                                isPresented: $choosingFiles, allowedContentTypes: [.jpeg, .heic, .png],
                                allowsMultipleSelection: true
                            ) { result in
                                do {
                                    let selected = try result.get()
                                    try require(
                                        selected.count + note.photos.count + picks.count <= 100, "每条记录最多 100 张照片")
                                    files = selected
                                } catch { status = (error as? TripError)?.errorDescription ?? "未添加文件" }
                            }
                        if !files.isEmpty {
                            HStack {
                                Text(
                                    "已选 \(files.count) 张 · "
                                        + files.prefix(2).map(\.lastPathComponent).joined(separator: "、")
                                ).lineLimit(1)
                                Spacer()
                                Button("取消选择") { files = [] }
                            }
                        }
                    #endif
                    Toggle("离线暂存原件", isOn: $offline)
                    Text(
                        offline
                            ? "照片先保存在本机，点同步时上传。收到 Mac 原件归档回执后再清理暂存。" : "照片先存本机，再将原件和可能包含的位置信息上传至 NJUBox。Mac 归档前会占用本机空间。"
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
                    if busy { ProgressView() }
                }
            }
        }.padding(20).frame(minWidth: 310, minHeight: 390)
            #if os(macOS)
                .frame(width: 510, height: 548)
            #endif
            .confirmationDialog(
                "从这条记录移除照片？相册与网盘原图会保留。", isPresented: Binding(get: { detach != nil }, set: { if !$0 { detach = nil } }),
                titleVisibility: .visible, presenting: detach
            ) { p in
                Button("确认移除", role: .destructive) { note.photos.removeAll { $0.id == p.id } }
                Button("取消", role: .cancel) {}
            }
            .disabled(busy).interactiveDismissDisabled(busy)
            .onAppear {
                guard !initialized else { return }
                initialized = true
                offline = offlineDefault
                note = draft.existing?.note ?? JournalNote()
                station = draft.stop ?? ""
                scope =
                    draft.stop != nil
                    ? "stop" : (draft.existing == nil ? scopeDefault : draft.existing?.day == nil ? "trip" : "day")
            }
    }
    @MainActor private func save() async {
        guard !busy, let state = model.state else { return }
        guard scope != "stop" || !station.isEmpty else {
            status = "请选择地点"
            return
        }
        busy = true
        defer { busy = false }
        do {
            try require(picks.count + files.count + note.photos.count <= 100, "每条记录最多 100 张照片")
            // Keep the editor unchanged on a partial import. Retrying the same selection
            // must not count already-staged photos twice against the batch limit.
            var saved = note
            var staged = Set<String>()
            #if os(macOS)
                for (i, file) in files.enumerated() {
                    status = "处理照片 \(i+1) / \(files.count+picks.count)"
                    let scoped = file.startAccessingSecurityScopedResource()
                    defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                    let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    try require(values.isRegularFile == true && values.isSymbolicLink != true, "请选取原始照片文件")
                    if let p = try await model.store.preparePhoto(file, excluding: saved.photos) {
                        saved.photos.append(p)
                        staged.insert(p.key)
                    }
                }
            #endif
            for (i, pick) in picks.enumerated() {
                status = "正在处理 \(i+1) / \(picks.count)"
                guard let file = try await pick.loadTransferable(type: PickedFile.self) else {
                    throw TripError("无法读取照片，请重新选择")
                }
                defer { try? FileManager.default.removeItem(at: file.url) }
                if let p = try await model.store.preparePhoto(file.url, excluding: saved.photos) {
                    saved.photos.append(p)
                    staged.insert(p.key)
                }
            }
            let day = scope == "trip" ? nil : (draft.existing?.day ?? model.dayID)
            try model.store.writeNote(state, note: saved, day: day, station: scope == "stop" ? station : nil)
            try model.select(state.plan)
            var message = "记录已保存在本机"
            if !offline, !staged.isEmpty, let updated = model.state {
                status = "记录已保存，正在上传照片…"
                do {
                    try await model.store.flush(updated, to: model.cloud(), only: staged)
                    message = "照片已上传，待同步记录和归档"
                } catch {
                    message = "记录和原件已存本机，照片待重新同步"
                }
            }
            model.notify(message)
            dismiss()
        } catch { status = (error as? TripError)?.errorDescription ?? "保存未完成。检查网络后重试，或选择离线暂存。" }
    }
}

struct PhotoTile: View {
    let asset: Photo
    @ObservedObject var model: TravelModel
    @State private var waiting = false
    @State private var loaded = false
    var body: some View {
        Button {
            Task { await fetch() }
        } label: {
            Group {
                if waiting {
                    ProgressView()
                } else if let img = image {
                    img.resizable().scaledToFill()
                } else {
                    Image(systemName: "icloud.and.arrow.down").font(.title2)
                }
            }.frame(width: 94, height: 94).background(Color.secondary.opacity(0.07)).clipShape(
                RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).disabled(waiting).accessibilityLabel("查看照片缩略图")
    }
    private var image: Image? {
        let file = asset.thumb(in: model.store.cacheRoot)
        #if os(iOS)
            return UIImage(contentsOfFile: file.path).map { Image(uiImage: $0) }
        #else
            return NSImage(contentsOf: file).map { Image(nsImage: $0) }
        #endif
    }
    @MainActor func fetch() async {
        waiting = true
        defer { waiting = false }
        do {
            let file = try model.store.localOriginal(asset)
            if FileManager.default.fileExists(atPath: file.path) {
                try asset.cache(file, in: model.store.cacheRoot)
            } else {
                let data = try await asset.fetch(model.cloud())
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try data.write(to: tmp, options: .withoutOverwriting)
                defer { try? FileManager.default.removeItem(at: tmp) }
                try asset.cache(tmp, in: model.store.cacheRoot)
            }
            loaded = true
        } catch { model.fail(error) }
    }
}

struct JournalView: View {
    @ObservedObject var model: TravelModel
    @State private var query = ""
    @State private var onlyDay = false
    @State private var directory = false
    @State private var exporting = false
    @State private var deletion: FieldEvent?
    @State private var progress = ""
    var body: some View {
        Group {
            #if os(macOS)
                if let s = model.state {
                    MemoryAlbum(
                        model: model, state: s, query: $query, today: $onlyDay, removal: $deletion,
                        exporting: exporting, progress: progress, export: { directory = true })
                }
            #else
                VStack(spacing: 12) {
                    if onlyDay { DayChooser(model: model) }
                    HStack {
                        TextField("搜索记录或地点", text: $query).textFieldStyle(.roundedBorder)
                        Button(onlyDay ? "全部记录" : "按日期") { onlyDay.toggle() }
                        Button("写记录") { model.noteDraft = NoteDraft(stop: nil) }.buttonStyle(.borderedProminent)
                    }.padding(.horizontal)
                    if let s = model.state {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 14) {
                                header(s)
                                if !progress.isEmpty { Text(progress).foregroundStyle(.secondary) }
                                if s.notes.isEmpty { Text("暂无旅行记录").foregroundStyle(.secondary) }
                                entries(s)
                                comparison(s)
                            }.padding()
                        }
                    }
                }
            #endif
        }.confirmationDialog(
            "移除这条记录？相册和已上传原件不会删除。", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
            presenting: deletion
        ) { e in
            Button("移除", role: .destructive) {
                if let s = model.state {
                    model.action {
                        try model.store.save(s, key: e.key, value: .removed, day: e.day, station: e.station)
                    }
                }
            }
        }
        #if os(macOS)
            .fileImporter(isPresented: $directory, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { Task { await export(url) } }
            }
        #endif
    }
    @ViewBuilder private func entries(_ s: TravelState) -> some View {
        ForEach(s.notes) { e in
            if let n = e.note, !onlyDay || e.day == model.dayID,
                query.isEmpty || (n.text + title(s, e)).localizedCaseInsensitiveContains(query)
            {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(title(s, e)).font(.headline)
                        Spacer()
                        Button("编辑") { model.noteDraft = NoteDraft(stop: e.station, existing: e) }
                        Button("移除", role: .destructive) { deletion = e }
                    }
                    if n.rating > 0 {
                        Text(String(repeating: "★", count: n.rating)).foregroundStyle(.orange)
                    }
                    if !n.text.isEmpty { Text(verbatim: n.text).textSelection(.enabled) }
                    if !n.photos.isEmpty {
                        ScrollView(.horizontal) {
                            HStack { ForEach(n.photos) { p in PhotoTile(asset: p, model: model) } }
                        }
                    }
                    Text(e.time.formatted()).font(.caption).foregroundStyle(.secondary)
                }.padding(14).background(
                    .secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 15))
            }
        }

    }
    private func compareText(_ s: TravelState, day: Day) -> String {
        let items = s.itinerary(day.id)
        let old = s.plan.planned(day.id)
        var lines = [String]()
        for (i, r) in items.enumerated() {
            var line = "\(i+1). "
            if let initial = s.original(r.id) {
                if initial.title != r.title { line += initial.title + " → " }
                line += r.title
                if let n = old.firstIndex(where: { $0.id == r.id }), n != i { line += "（原第 \(n+1) 站）" }
            } else {
                line += r.title + "（临时）"
            }
            if let v = s.visit(r.id) {
                switch v.state {
                case .arrived: line += " · 已到达"
                case .done: line += " · 已完成"
                case .skipped: line += " · 跳过 " + v.reason
                }
            }
            lines.append(line)
        }
        return lines.isEmpty ? "没有安排" : lines.joined(separator: "\n")
    }
    @ViewBuilder private func comparison(_ s: TravelState) -> some View {
        Text("行程对比").font(.title3.bold())
        let days = s.plan.days.filter { !onlyDay || $0.id == model.dayID }
        ForEach(days) { day in
            Text(day.date + " · " + day.city).font(.headline)
            Text(verbatim: compareText(s, day: day)).lineSpacing(7)
            Divider()
        }
    }
    func title(_ s: TravelState, _ e: FieldEvent) -> String {
        if let d = s.plan.days.first(where: { $0.id == e.day }) {
            let name = e.station.flatMap { s.stop($0)?.title }
            return d.date + " · " + (name ?? d.city)
        }
        return e.day == nil ? "整趟旅行" : "历史记录"
    }
    func header(_ s: TravelState) -> some View {
        let pending = model.store.waiting(s).count
        let retained = model.store.retained(s).count
        let done = s.activeEvents.compactMap { e -> FieldStop? in
            if case .visit(let v) = e.value, v.state == .done { return v.original }
            return nil
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(done.count) 站完成  ·  \(s.notes.count) 条记录  ·  \(s.photos.count) 张照片").font(.headline)
            if pending > 0 { Text("\(pending) 张照片待同步").foregroundStyle(.orange) }
            if retained > pending { Text("\(retained - pending) 张原件等待 Mac 归档确认").foregroundStyle(.secondary) }
            #if os(macOS)
                if !s.photos.isEmpty { Button("导出原图…") { directory = true }.disabled(exporting) }
                if !done.isEmpty { DisclosureGroup("已到访地点") { DayOverview(rows: done) } }
            #endif
        }
    }
    #if os(macOS)
        @MainActor func export(_ dir: URL) async {
            guard let s = model.state else { return }
            exporting = true
            defer { exporting = false }
            let scoped = dir.startAccessingSecurityScopedResource()
            defer { if scoped { dir.stopAccessingSecurityScopedResource() } }
            do {
                for (i, p) in s.photos.enumerated() {
                    let dest = dir.appendingPathComponent(p.key)
                    if FileManager.default.fileExists(atPath: dest.path) {
                        try p.check(Data(contentsOf: dest, options: .mappedIfSafe))
                        continue
                    }
                    let local = try model.store.localOriginal(p)
                    let bytes: Data
                    if FileManager.default.fileExists(atPath: local.path) {
                        bytes = try Data(contentsOf: local, options: .mappedIfSafe)
                    } else {
                        bytes = try await p.fetch(model.cloud())
                    }
                    try p.check(bytes)
                    try bytes.write(to: dest, options: .withoutOverwriting)
                    progress = "已导出 \(i+1) / \(s.photos.count)"
                }
                progress = "原图已校验并导出"
            } catch {
                progress = "批量导出已停止，已有文件不会覆盖"
                model.fail(error)
            }
        }
    #endif
}
