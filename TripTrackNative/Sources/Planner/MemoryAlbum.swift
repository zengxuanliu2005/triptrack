import SwiftUI
import TripCore

/// A single selected account of a day with its own photos and spending.
/// Loading a cloud original is explicit, and the decoded copy stays in memory.
struct MemoryAlbum: View {
    @ObservedObject var model: TravelModel
    let state: TravelState
    @Binding var query: String
    @Binding var today: Bool
    @Binding var removal: FieldEvent?
    let exporting: Bool
    let progress: String
    let export: () -> Void
    @State private var selected: String?
    @State private var recap = false
    private func title(_ entry: FieldEvent) -> String {
        if let id = entry.station, let stop = state.stop(id) { return stop.title }
        return state.plan.days.first { $0.id == entry.day }?.city ?? "整趟旅行"
    }
    private func date(_ entry: FieldEvent) -> String {
        if let d = state.plan.days.first(where: { $0.id == entry.day }) { return d.date }
        return entry.time.formatted(date: .numeric, time: .omitted)
    }
    var body: some View {
        let entries = state.notes.filter { e in
            (!today || e.day == model.dayID)
                && (query.isEmpty
                    || (title(e) + (e.note?.text ?? "") + date(e)).localizedCaseInsensitiveContains(query))
        }.sorted { a, b in
            let da = date(a)
            let db = date(b)
            return da == db ? a.time < b.time : da < db
        }
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("旅行回顾").font(.title2.bold())
                Text("\(state.notes.count) 条记录  ·  \(state.photos.count) 张照片").font(.callout).foregroundStyle(
                    Color.slate)
                if !progress.isEmpty { Text(progress).font(.caption) }
                Spacer()
                Button("行程对比") { recap = true }
                Button("导出原图", action: export).disabled(state.photos.isEmpty || exporting)
                Button("写记录", systemImage: "square.and.pencil") { model.noteDraft = NoteDraft(stop: nil) }.buttonStyle(
                    Primary())
            }.padding(.horizontal, 21).frame(height: 56)
            if today { DayChooser(model: model).padding(.bottom, 12) }
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 12) {
                    HStack {
                        TextField("搜索地点、日期或文字", text: $query).textFieldStyle(.roundedBorder)
                        Button(today ? "全部" : "按日") { today.toggle() }.buttonStyle(.plain).foregroundStyle(Color.lagoon)
                    }
                    ScrollView {
                        LazyVStack(spacing: 5) {
                            ForEach(entries) { entry in
                                let active =
                                    entry.id == (selected ?? entries.first?.id)
                                    || (entry.id == entries.first?.id && !entries.contains { $0.id == selected })
                                Button {
                                    selected = entry.id
                                } label: {
                                    HStack(spacing: 10) {
                                        if let photo = entry.note?.photos.first {
                                            AlbumThumb(photo: photo, store: model.store, size: 48)
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(date(entry)).font(.caption).foregroundStyle(Color.slate)
                                            Text(title(entry)).font(.headline).lineLimit(1)
                                            if let text = entry.note?.text, !text.isEmpty {
                                                Text(verbatim: text).font(.callout).foregroundStyle(Color.slate)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }.padding(11).background(
                                        active ? Color.tide : .clear, in: RoundedRectangle(cornerRadius: 12)
                                    ).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }.padding(14).frame(width: 272).background(Color.paper)
                Divider()
                if let entry = entries.first(where: { $0.id == selected }) ?? entries.first, let note = entry.note {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 17) {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(date(entry)).font(.callout.weight(.medium)).foregroundStyle(Color.slate)
                                    Text(title(entry)).font(.system(size: 26, weight: .semibold))
                                }
                                Spacer()
                                Button("编辑", systemImage: "pencil") {
                                    if let day = entry.day { model.dayID = day }
                                    model.noteDraft = NoteDraft(stop: entry.station, existing: entry)
                                }
                                Menu {
                                    Button("移除记录", role: .destructive) { removal = entry }
                                } label: {
                                    Image(systemName: "ellipsis.circle").font(.title3)
                                }.menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
                            }
                            if !note.photos.isEmpty { AlbumPhoto(model: model, photos: note.photos).id(entry.id) }
                            if note.rating > 0 {
                                Text(String(repeating: "★", count: note.rating)).font(.title3).foregroundStyle(
                                    Color.orange)
                            }
                            if !note.text.isEmpty {
                                Text(verbatim: note.text).font(.system(size: 16)).lineSpacing(6).textSelection(.enabled)
                            }
                            let linked = state.bills.filter { entry.station != nil && $0.station == entry.station }
                            if !linked.isEmpty {
                                Divider()
                                Text("关联消费").font(.headline)
                                ForEach(linked) { e in
                                    if let bill = e.bill {
                                        HStack {
                                            Text(bill.label)
                                            Spacer()
                                            Text(Money.show(bill.signed, bill.currency)).monospacedDigit()
                                        }
                                    }
                                }
                            }
                        }.padding(26).frame(maxWidth: 780)
                    }.frame(maxWidth: .infinity)
                } else {
                    EmptyPanel(
                        icon: "photo.on.rectangle.angled", title: query.isEmpty ? "还没有图文记录" : "没有匹配的记录",
                        hint: query.isEmpty ? "点「写记录」，选择照片或写下旅途见闻。" : "可以试试地名或日期。")
                }
            }
        }.sheet(isPresented: $recap) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("行程对比").font(.title2.bold())
                    Spacer()
                    Button("完成") { recap = false }.keyboardShortcut(.cancelAction)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        let visits = state.activeEvents.compactMap { $0.visit }.filter { $0.state == .done }.map(
                            \.original)
                        if !visits.isEmpty { DisclosureGroup("已到访 \(visits.count) 站") { DayOverview(rows: visits) } }
                        ForEach(state.plan.days) { d in
                            Text(d.date + "  " + d.city).font(.headline)
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("原计划").foregroundStyle(Color.slate)
                                    ForEach(state.plan.planned(d.id)) { s in Text(state.original(s.id)?.title ?? "地点") }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("实际行程").foregroundStyle(Color.slate)
                                    ForEach(state.itinerary(d.id)) { s in
                                        let status = state.visit(s.id)
                                        Text(
                                            s.title
                                                + (status?.state == .done
                                                    ? "  ✓"
                                                    : status?.state == .skipped
                                                        ? "  已跳过 " + (status?.reason ?? "")
                                                        : status?.state == .arrived ? "  已到达" : ""))
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Divider()
                        }
                    }
                }
            }.padding(24).frame(width: 620, height: 520)
        }
    }
}

private struct AlbumThumb: View {
    let photo: Photo
    let store: Store
    let size: CGFloat
    var body: some View {
        Group {
            if let image = NSImage(contentsOf: photo.thumb(in: store.cacheRoot)) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundStyle(Color.slate)
            }
        }.frame(width: size, height: size).background(Color.linen).clipShape(RoundedRectangle(cornerRadius: 9))
    }
}

private struct AlbumPhoto: View {
    @ObservedObject var model: TravelModel
    let photos: [Photo]
    @State private var index = 0
    @State private var image: NSImage?
    @State private var loading = false
    @State private var full = false
    @State private var error = ""
    private var photo: Photo { photos[index] }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Color.black.opacity(0.055)
                if let original = image ?? NSImage(contentsOf: photo.thumb(in: model.store.cacheRoot)) {
                    Image(nsImage: original).resizable().scaledToFit()
                } else {
                    Image(systemName: "photo").font(.largeTitle).foregroundStyle(Color.slate)
                }
                if loading { ProgressView().controlSize(.large) }
            }.frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .bottomTrailing) {
                    Button(image == nil ? "载入原图" : "放大") {
                        if image == nil { Task { await load(photo, allowCloud: true) } } else { full = true }
                    }.disabled(loading).padding(10)
                }
            if !error.isEmpty { Text(error).foregroundStyle(Color.ember) }
            if photos.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(photos.indices, id: \.self) { i in
                            Button {
                                image = nil
                                index = i
                            } label: {
                                AlbumThumb(photo: photos[i], store: model.store, size: 60)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9).stroke(
                                            i == index ? Color.lagoon : .clear, lineWidth: 2))
                            }.buttonStyle(.plain).padding(2).help("第 \(i+1) 张")
                        }
                    }
                }
            }
        }.task(id: photo.id) { await load(photo, allowCloud: false) }
            .sheet(isPresented: $full) {
                VStack(spacing: 12) {
                    HStack {
                        Text("\(index+1) / \(photos.count)")
                        Spacer()
                        Button("关闭") { full = false }.keyboardShortcut(.cancelAction)
                    }
                    if let image { Image(nsImage: image).resizable().scaledToFit() }
                }.padding(18).frame(
                    width: min(960, (NSScreen.main?.visibleFrame.width ?? 1000) - 100),
                    height: min(720, (NSScreen.main?.visibleFrame.height ?? 800) - 140))
            }
    }
    @MainActor private func load(_ asset: Photo, allowCloud: Bool) async {
        loading = true
        error = ""
        defer { if asset.id == photo.id { loading = false } }
        do {
            let url = try model.store.localOriginal(asset)
            if FileManager.default.fileExists(atPath: url.path) {
                image = NSImage(contentsOf: url)
            } else if allowCloud {
                let bytes = try await asset.fetch(model.cloud())
                guard asset.id == photo.id, !Task.isCancelled else { return }
                image = NSImage(data: bytes)
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try bytes.write(to: file, options: .withoutOverwriting)
                defer { try? FileManager.default.removeItem(at: file) }
                try asset.cache(file, in: model.store.cacheRoot)
            }
        } catch { self.error = "原图未能加载，请检查同步设置。" }
    }
}
