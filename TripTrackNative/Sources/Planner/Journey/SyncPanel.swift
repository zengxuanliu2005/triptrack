import Security
import SwiftUI
import TripCore
import UniformTypeIdentifiers

enum LibrarySecret {
    static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "org.triptrack.private-library",
        kSecAttrAccount as String: "NJUBox",
        kSecAttrSynchronizable as String: false,
    ]
    static func read() throws -> String {
        var q = query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let d = result as? Data,
            let s = String(data: d, encoding: .utf8)
        else {
            throw TripError("请在同步设置里填写资料库令牌")
        }
        return s
    }
    static func save(_ secret: String) throws {
        var q = query
        let attrs: [String: Any] = [
            kSecValueData as String: Data(secret.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var rc = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if rc == errSecItemNotFound {
            q.merge(attrs) { _, r in r }
            rc = SecItemAdd(q as CFDictionary, nil)
        }
        try require(rc == errSecSuccess, "钥匙串保存失败，可改用仅本次使用")
    }
    static func forget() throws {
        let rc = SecItemDelete(query as CFDictionary)
        try require(rc == errSecSuccess || rc == errSecItemNotFound, "未能移除本机令牌")
    }
}

struct SyncPanel: View {
    @ObservedObject var model: TravelModel
    @Environment(\.dismiss) var dismiss
    @State private var token = ""
    @State private var remember = false
    @State private var credentials = false
    @State private var available = [PublishedPlan]()
    @State private var status = ""
    @State private var unlinkedSummary = ""
    @State private var exporting = false
    @State private var askForget = false
    @State private var archive: TripFileDocument?
    @State private var confirmPublish = false
    @State private var confirmLibrary = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("同步与备份").font(.title2.bold())
                Spacer()
                Button("关闭") { dismiss() }.disabled(model.syncing)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label("NJUBox", systemImage: "externaldrive")
                        Spacer()
                        Text("triptrack/test/").font(.callout).foregroundStyle(.secondary)
                    }.font(.headline)
                    DisclosureGroup("连接设置", isExpanded: $credentials) {
                        VStack(alignment: .leading, spacing: 10) {
                            SecureField("资料库令牌，留空使用已保存的令牌", text: $token).textFieldStyle(.roundedBorder)
                                #if os(iOS)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                                #endif
                            Toggle("保存在本机钥匙串", isOn: $remember)
                            Button("移除本机令牌", role: .destructive) { askForget = true }
                        }.padding(.top, 8)
                    }
                    Text("仅使用测试目录。资料库成员可查看已上传的行程、照片和记录。").font(.caption).foregroundStyle(.secondary)
                    Divider()
                    if model.syncing { ProgressView() }
                    if !status.isEmpty { Text(status).font(.callout).foregroundStyle(.secondary) }
                    if !unlinkedSummary.isEmpty {
                        Label(unlinkedSummary, systemImage: "photo.on.rectangle").font(.callout)
                    }
                    if let s = model.state {
                        let retained = model.store.retained(s)
                        if !retained.isEmpty {
                            let mb = ByteCountFormatter.string(
                                fromByteCount: Int64(retained.reduce(0) { $0 + $1.size }), countStyle: .file)
                            Text("本机暂存 \(retained.count) 张原件（\(mb)），等待 Mac 归档确认。").font(.callout).foregroundStyle(
                                .secondary)
                        }
                        HStack {
                            Text(s.plan.trip.name).font(.headline)
                            Spacer()
                            Text(model.syncLabel).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if model.desktop {
                            Button("发布并同步", systemImage: "arrow.triangle.2.circlepath") { confirmPublish = true }
                                .buttonStyle(.borderedProminent).controlSize(.large)
                        } else {
                            Button("同步本次旅行") { sync(s.plan) }.buttonStyle(.borderedProminent)
                        }
                        if !s.conflicts.isEmpty {
                            Text("存在 \(s.conflicts.count) 个冲突。" + (model.desktop ? "请选择要保留的版本。" : "请在 Mac 选择要保留的版本。"))
                                .foregroundStyle(.orange)
                            ForEach(s.conflicts, id: \.self) { key in
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(s.heads[key] ?? []) { e in
                                        Text(e.value.summary).font(.headline)
                                        Text((e.device == s.plan.writer ? "Mac" : "手机") + " · " + e.time.formatted())
                                            .font(.caption)
                                        if model.desktop { Button("保留此版本") { resolve(s, key, e.id) } }
                                    }
                                    if model.desktop && s.heads[key]?.count == 1 {
                                        Text("原计划已移除或调整这站，记录仍保存在本机。").font(.caption)
                                        Button("撤销这条现场变更") { resolve(s, key, nil) }
                                    }
                                }.padding().background(
                                    Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    if !model.desktop {
                        Button("查看云端旅行") { discover() }
                        ForEach(available, id: \.id) { p in
                            Button {
                                sync(p)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(p.trip.name)
                                    Text((p.trip.startDate ?? "日期待定") + " · \(p.days.count) 天").font(.caption)
                                }
                            }.buttonStyle(.bordered)
                        }
                    }
                    Divider()
                    if model.state != nil {
                        Button(model.desktop ? "发布全部收藏" : "下载全部收藏", systemImage: "bookmark") {
                            if model.desktop { confirmLibrary = true } else { exchangeFavorites() }
                        }
                        Divider()
                    }
                    #if os(macOS)
                        if model.desktop {
                            PackageActions(model: model)
                            Divider()
                        }
                    #endif
                    Label("计划与记录 · JSON", systemImage: "doc.text").font(.headline)
                    Text("含预订和照片索引，不含原图、待传文件或订单附件。").font(.caption)
                    if let state = model.state {
                        Button("导出计划与记录") {
                            do {
                                archive = TripFileDocument(try TravelFile.wrap(JourneyBackup(state)))
                                exporting = true
                            } catch { status = "备份失败" }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).disabled(model.syncing)
            }
        }.padding(20).frame(minWidth: 305, minHeight: 390)
            .task(id: model.syncing) {
                guard !model.syncing else { return }
                let store = model.store
                do {
                    let info = try await Task.detached(priority: .utility) { try store.unlinkedPhotos() }.value
                    guard !Task.isCancelled else { return }
                    let size = ByteCountFormatter.string(fromByteCount: info.bytes, countStyle: .file)
                    unlinkedSummary = info.count == 0 ? "" : "另有 \(info.count) 张暂存照片未关联记录（\(size)），已保留在本机。"
                } catch {
                    if !Task.isCancelled { unlinkedSummary = "无法核对本机暂存照片。" }
                }
            }
            #if os(macOS)
                .frame(width: 506, height: 532)
            #endif
            .interactiveDismissDisabled(model.syncing)
            .confirmationDialog(
                "将所有旅行的收藏名称、类别、地址和位置发布到 triptrack/test/？", isPresented: $confirmLibrary, titleVisibility: .visible
            ) {
                Button("发布全部收藏") { exchangeFavorites() }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("发布这趟旅行并将缺少的照片原件下载到 Mac 归档？", isPresented: $confirmPublish, titleVisibility: .visible) {
                Button("发布并同步") { if let plan = model.state?.plan { sync(plan) } }
            }
            .confirmationDialog("只移除此设备的 NJUBox 令牌？", isPresented: $askForget, titleVisibility: .visible) {
                Button("移除", role: .destructive) {
                    do {
                        try LibrarySecret.forget()
                        model.session = nil
                        token = ""
                        status = "本机令牌已移除"
                    } catch { status = "移除失败" }
                }
            }
            .fileExporter(
                isPresented: $exporting, document: archive, contentType: .json, defaultFilename: "TripTrack-backup"
            ) { r in
                switch r {
                case .success: status = "已导出 JSON，不含原件和附件。"
                case .failure: status = "未导出"
                }
            }
    }
    func resolve(_ s: TravelState, _ key: String, _ id: String?) {
        do {
            try model.store.resolve(s, key: key, keeping: id)
            try model.select(s.plan)
            status = "已选定，下一次同步会发布决定"
        } catch { status = "记录已变化，请刷新后重试" }
    }
    func client() throws -> NJUCloud {
        guard !token.isEmpty else { return try model.cloud() }
        let c = try NJUCloud(token: token)
        if remember { try LibrarySecret.save(token) }
        model.session = c
        token = ""
        return c
    }
    func execute(for plan: PublishedPlan? = nil, _ task: @escaping (NJUCloud) async throws -> Void) {
        guard !model.syncing else { return }
        model.syncing = true
        status = ""
        Task { @MainActor in
            defer { model.syncing = false }
            do {
                let c = try client()
                try await task(c)
            } catch {
                status = (error as? TripError)?.errorDescription ?? "同步失败，已保留本机数据。检查网络后重试。"
                credentials = true
                if let plan {
                    do { try model.setSyncFailed(true, for: plan) } catch { status += " 未能保存同步状态。" }
                }
            }
        }
    }
    func exchangeFavorites() {
        guard let state = model.state else { return }
        execute { cloud in
            let n = try await model.store.exchangeLibrary(for: state.plan, publish: model.desktop, cloud: cloud)
            try model.select(state.plan)
            status = (model.desktop ? "已发布" : "已载入") + " \(n) 个收藏"
        }
    }
    func discover() {
        execute { c in
            available = try await JourneySync.discover(c)
            status = available.isEmpty ? "未发现旅行，请在 Mac 发布计划。" : "选择要下载的旅行"
        }
    }
    func sync(_ p: PublishedPlan) {
        execute(for: p) { c in
            let state = try await JourneySync.run(store: model.store, plan: p, desktop: model.desktop, cloud: c)
            try model.setSyncFailed(false, for: state.plan)
            try model.select(state.plan)
            status = "同步完成 · " + Date().formatted()
        }
    }
}

#if os(macOS)
    private struct PackageActions: View {
        @ObservedObject var model: TravelModel
        @State private var preview: TravelPackage?
        @State private var message = ""
        @State private var exported: URL?
        @State private var checking = false

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Label("旅行包", systemImage: "shippingbox").font(.headline)
                Text("含本次行程、记录、关联照片原件和订单附件。未关联的文件需另存。旅行包未加密，请妥善保管。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if let plan = model.state?.plan {
                        Button("导出旅行包…") { choose(destination: plan) }
                    }
                    Button("检查与恢复…") { choose(destination: nil) }
                }
                if !message.isEmpty {
                    Text(message).font(.callout).textSelection(.enabled)
                }
                if let exported {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([exported]) }
                }
            }
            .alert("恢复为独立副本？", isPresented: $checking, presenting: preview) { item in
                Button("取消", role: .cancel) { preview = nil }
                Button("确认恢复") { process(item.url, preview: item) }
            } message: { item in
                Text(item.name + "\n" + details(item) + "\n原旅行保持不变。")
            }
        }

        private func details(_ item: TravelPackage) -> String {
            if item.legacy {
                return "旧版 JSON 仅恢复计划与记录，含 \(item.photoCount) 张照片索引。没有原图和订单附件。"
            }
            return "\(item.photoCount) 张照片（含 \(item.pendingCount) 张暂存） · \(item.attachmentCount) 份订单附件"
        }

        private func choose(destination plan: PublishedPlan?) {
            let panel = NSOpenPanel()
            panel.title = plan == nil ? "选择旅行包文件夹或旧版 JSON" : "选择旅行包保存位置"
            panel.canChooseDirectories = true
            panel.canCreateDirectories = plan != nil
            panel.canChooseFiles = plan == nil
            panel.allowsMultipleSelection = false
            panel.prompt = plan == nil ? "检查" : "导出"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            process(url, plan: plan)
        }

        private func process(_ url: URL, plan: PublishedPlan? = nil, preview item: TravelPackage? = nil) {
            guard !model.syncing else { return }
            exported = nil
            preview = nil
            model.syncing = true
            message = plan != nil ? "正在导出并逐件校验…" : item != nil ? "正在恢复并核对副本…" : "正在检查文件…"
            let store = model.store
            Task { @MainActor in
                let access = url.startAccessingSecurityScopedResource()
                defer {
                    if access { url.stopAccessingSecurityScopedResource() }
                    model.syncing = false
                }
                do {
                    if let plan {
                        exported = try await Task.detached(priority: .userInitiated) {
                            try store.exportPackage(plan, into: url)
                        }.value
                        message = "旅行包已导出，原件与附件校验通过。"
                    } else if let item {
                        _ = try await Task.detached(priority: .userInitiated) {
                            try store.restorePackage(item)
                        }.value
                        message = item.legacy ? "已恢复计划与记录，未恢复原图和附件。" : "已恢复独立副本，原件与附件已核对。"
                        NotificationCenter.default.post(name: .init("TripTrackRestored"), object: nil)
                    } else {
                        let result = try await Task.detached(priority: .userInitiated) {
                            try TravelPackage.inspect(url)
                        }.value
                        message = details(result)
                        if result.problems.isEmpty {
                            preview = result
                            checking = true
                        } else {
                            message +=
                                "\n无法恢复，共 \(result.problems.count) 项异常\n"
                                + result.problems.prefix(8).joined(separator: "\n")
                        }
                    }
                } catch {
                    message = (error as? TripError)?.errorDescription ?? "操作未完成，请检查文件完整性与读写权限。"
                }
            }
        }
    }
#endif
