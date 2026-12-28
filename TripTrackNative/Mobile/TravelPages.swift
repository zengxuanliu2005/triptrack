import SwiftUI
import TripCore

struct TravelRecords: View {
    @ObservedObject var model: TravelModel
    @State private var scope = 0
    var body: some View {
        VStack(spacing: 14) {
            Picker("记录类型", selection: $scope) {
                Text("日历").tag(0)
                Text("图文").tag(1)
                Text("账本").tag(2)
                Text("预订").tag(3)
            }.pickerStyle(.segmented).padding(.horizontal)
            if scope == 3 {
                BookingList(model: model)
            } else if scope == 2 {
                LedgerView(model: model)
            } else if scope == 1 {
                JournalView(model: model)
            } else if let state = model.state {
                RecordCalendar(model: model, state: state)
            }
        }
    }
}

struct PersonalPage: View {
    @ObservedObject var model: TravelModel
    let sync: () -> Void
    let importFile: () -> Void
    @AppStorage("profile.name") private var name = "旅行者"
    @AppStorage("profile.about") private var about = ""
    @State private var edit = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        edit = true
                    } label: {
                        HStack(spacing: 16) {
                            Text(String(name.prefix(1))).font(.title.bold()).foregroundStyle(.black)
                                .frame(width: 64, height: 64).background(Color.mintBlue.gradient, in: Circle())
                            VStack(alignment: .leading, spacing: 6) {
                                Text(name).font(.title2.bold()).foregroundStyle(.primary).lineLimit(2)
                                Text(about.isEmpty ? "添加个人简介" : about).font(.subheadline).foregroundStyle(.secondary)
                                    .lineLimit(4)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "square.and.pencil").foregroundStyle(.teal)
                        }.padding(.vertical, 12).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("编辑个人资料")
                }
                Section {
                    Button(action: sync) {
                        HStack {
                            Label("同步与备份", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            Text(model.syncLabel).font(.footnote).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }.foregroundStyle(.primary)
                    Button("导入行程文件", systemImage: "square.and.arrow.down", action: importFile).foregroundStyle(.primary)
                    NavigationLink {
                        TripArchive(model: model)
                    } label: {
                        Label("归档与最近删除", systemImage: "archivebox")
                    }
                    NavigationLink {
                        TravelPreferences(model: model)
                    } label: {
                        Label("设置", systemImage: "gearshape")
                    }
                }
            }.scrollContentBackground(.hidden).navigationTitle("个人")
                .sheet(isPresented: $edit) {
                    EditProfile(name: name, about: about) { newName, newAbout in
                        name = newName
                        about = newAbout
                        model.notify("资料已保存")
                    }
                }
        }
    }
}
private struct EditProfile: View {
    @State var name: String
    @State var about: String
    let save: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("昵称") {
                    TextField("昵称", text: $name).onChange(of: name) { _, v in name = String(v.prefix(24)) }
                }
                Section("个人简介") {
                    TextField("介绍一下自己", text: $about, axis: .vertical).lineLimit(3...6).onChange(of: about) { _, v in
                        about = String(v.prefix(160))
                    }
                }
            }.navigationTitle("编辑资料").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        Button("保存") {
                            save(clean, about.trimmingCharacters(in: .whitespacesAndNewlines))
                            dismiss()
                        }.disabled(clean.isEmpty)
                    }
                }
        }.presentationDetents([.medium, .large])
    }
}
struct TravelPreferences: View {
    @ObservedObject var model: TravelModel
    @AppStorage("bill.currency") private var currency = "CNY"
    @AppStorage("bill.reuse") private var reuse = true
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("day.showTimes") private var showTimes = true
    @AppStorage("day.confirmRoute") private var confirmRoute = false
    @AppStorage("day.defaultView") private var startView = DayPose.startup(
        nil, legacyMap: UserDefaults.standard.object(forKey: "day.openMap") as? Bool
    ).rawValue
    @AppStorage("journal.offline") private var offline = false
    @AppStorage("journal.scope") private var scope = "day"
    var body: some View {
        Group {
            Form {
                Section("外观") {
                    Picker(selection: $appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    } label: {
                        Label("主题", systemImage: "circle.lefthalf.filled")
                    }
                }
                Section("行程与导航") {
                    Picker("默认视图", selection: $startView) {
                        Text("大地图").tag(DayPose.map.rawValue)
                        Text("地图＋列表").tag(DayPose.overview.rawValue)
                        Text("纯列表").tag(DayPose.focus.rawValue)
                    }
                    Toggle("显示路段耗时", isOn: $showTimes)
                    Toggle("导航前选择起点和方式", isOn: $confirmRoute)
                }
                Section("照片与记录") {
                    Picker("新记录默认关联", selection: $scope) {
                        Text("当天").tag("day")
                        Text("整趟旅行").tag("trip")
                    }
                    Toggle("默认离线暂存照片", isOn: $offline)
                }
                Section("API 与密钥") {
                    NavigationLink {
                        CloudKeyForm(model: model)
                    } label: {
                        Label("NJUBox API 令牌", systemImage: "key")
                    }
                }
                Section("记账") {
                    Picker(selection: $currency) {
                        ForEach(Money.supported, id: \.self) { code in
                            Text(
                                (Locale(identifier: "zh_CN").localizedString(forCurrencyCode: code) ?? code) + " · "
                                    + code
                            ).tag(code)
                        }
                    } label: {
                        Label("默认币种", systemImage: "banknote")
                    }
                    Toggle(isOn: $reuse) { Label("沿用付款人和分摊", systemImage: "person.2") }
                }
                PhoneUpdateSettings()
            }.navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct PhoneUpdateSettings: View {
    @State private var checking = false
    @State private var release: ReleaseInfo?
    @State private var message = ""
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0

    var body: some View {
        Section {
            LabeledContent("TripTrack", value: "\(version) (\(build))")
            Button {
                checking = true
                message = ""
                release = nil
                Task {
                    defer { checking = false }
                    do {
                        let key = Bundle.main.object(forInfoDictionaryKey: "TTUpdatePublicKey") as? String ?? ""
                        let latest = try await ReleaseInfo.latest(publicKey: key)
                        if latest.build > build { release = latest } else { message = "已是最新版本" }
                    } catch {
                        message = (error as? TripError)?.errorDescription ?? "暂时无法检查更新，请稍后重试"
                    }
                }
            } label: {
                if checking { ProgressView() } else { Label("检查更新", systemImage: "arrow.triangle.2.circlepath") }
            }.disabled(checking)
            if let release {
                Link("查看 \(release.version) (\(release.build))", destination: release.page)
                ShareLink(item: release.page) { Label("分享安装页面", systemImage: "square.and.arrow.up") }
            }
        } footer: {
            if release != nil { Text("请在 Mac 下载 IPA，用原账户签名并覆盖安装。") } else if !message.isEmpty { Text(message) }
        }
    }
}

private struct CloudKeyForm: View {
    @ObservedObject var model: TravelModel
    @State private var entry = ""
    @State private var confirm = false
    @State private var status = ""
    var body: some View {
        Form {
            Section {
                SecureField("填写新令牌", text: $entry).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("存入本机钥匙串") { confirm = true }.disabled(entry.isEmpty || model.syncing)
            } footer: {
                Text("仅用于 NJUBox 的 triptrack/test/。若已有令牌，保存后会替换本机副本。")
            }
            if !status.isEmpty { Text(status) }
        }
        .navigationTitle("NJUBox API 令牌").navigationBarTitleDisplayMode(.inline)
        .alert("保存新令牌？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("保存") {
                let token = entry.trimmingCharacters(in: .whitespacesAndNewlines)
                do {
                    let session = try NJUCloud(token: token)
                    try LibrarySecret.save(token)
                    model.session = session
                    entry = ""
                    status = "已保存，尚未联网验证。"
                } catch { status = (error as? TripError)?.errorDescription ?? "保存失败" }
            }
        }
        .onDisappear { entry = "" }
    }
}

struct TripDrawer: View {
    @ObservedObject var model: TravelModel
    @Binding var open: Bool
    let choose: (PublishedPlan) -> Void
    @State private var deleting: PublishedPlan?
    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geo in
            let width = min(338, geo.size.width * 0.78)
            let visible = min(width, max(0, (open ? width : 0) + drag))
            ZStack(alignment: .leading) {
                if visible > 0 {
                    Color.black.opacity(0.52 * visible / width).ignoresSafeArea()
                        .onTapGesture { set(false) }.accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Text("我的旅行").font(.title2.bold())
                            Spacer()
                            Button {
                                set(false)
                            } label: {
                                Image(systemName: "xmark").font(.body.weight(.medium))
                                    .foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                            }.accessibilityLabel("关闭侧栏")
                        }.padding(.leading, 8)
                        ScrollView {
                            VStack(spacing: 8) {
                                ForEach(model.visiblePlans, id: \.id) { plan in
                                    let active = plan.id == model.state?.plan.id
                                    Button {
                                        choose(plan)
                                        set(false)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "suitcase").font(.title3)
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(plan.trip.name).font(.headline).lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                if let start = plan.trip.startDate, let end = plan.trip.endDate {
                                                    Text(start + " – " + end).font(.caption.monospacedDigit())
                                                        .foregroundStyle(.secondary).minimumScaleFactor(0.78).lineLimit(
                                                            1)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                            if active { Image(systemName: "checkmark").font(.body.bold()) }
                                        }.padding(.horizontal, 12).padding(.vertical, 15)
                                            .foregroundStyle(active ? Color.teal : Color.primary)
                                            .background(
                                                active ? Color.teal.opacity(0.16) : .clear,
                                                in: RoundedRectangle(cornerRadius: 16)
                                            )
                                            .contentShape(Rectangle())
                                    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                                        .contextMenu {
                                            Button("归档", systemImage: "archivebox") {
                                                set(false)
                                                model.classify(plan, as: .archived)
                                            }
                                            Button("删除", systemImage: "trash", role: .destructive) { deleting = plan }
                                        }
                                }
                            }
                        }
                    }.padding(14).frame(width: width).frame(maxHeight: .infinity, alignment: .top)
                        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
                        .offset(x: visible - width)
                        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape) { set(false) }
                }
                if !open {
                    Color.clear.frame(width: 14).contentShape(Rectangle()).accessibilityHidden(true)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Path(CGRect(x: 0, y: 0, width: open ? geo.size.width : 14, height: geo.size.height)))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .updating($drag) { v, delta, _ in
                            if abs(v.translation.width) > abs(v.translation.height) { delta = v.translation.width }
                        }
                        .onEnded { v in
                            guard abs(v.translation.width) > abs(v.translation.height) else { return }
                            if v.predictedEndTranslation.width > 60 {
                                set(true)
                            } else if v.predictedEndTranslation.width < -60 {
                                set(false)
                            }
                        })
        }
        .alert(
            "删除这趟旅行？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { trip in
            Button("取消", role: .cancel) {}
            Button("确认删除", role: .destructive) {
                set(false)
                model.classify(trip, as: .trash)
            }
        } message: { trip in
            Text("「" + trip.trip.name + "」将移到本机的最近删除。可以恢复，不影响 Mac 和网盘。")
        }
    }
    private func set(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { open = value }
    }
}

struct TripArchive: View {
    @ObservedObject var model: TravelModel
    var body: some View {
        List {
            group(.archived, "已归档")
            group(.trash, "最近删除")
        }.navigationTitle("归档与最近删除").navigationBarTitleDisplayMode(.inline)
    }
    private func group(_ status: TripShelf, _ title: String) -> some View {
        let items = model.plans.filter { model.shelf[$0.id] == status }.sorted(by: PublishedPlan.newestFirst)
        return Section(title) {
            if items.isEmpty { Text("暂无旅行").foregroundStyle(.secondary) }
            ForEach(items, id: \.id) { p in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.trip.name).font(.headline)
                        if let date = p.trip.startDate { Text(date).font(.footnote).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Button("恢复") { model.classify(p, as: .active) }
                }
            }
        }
    }
}
