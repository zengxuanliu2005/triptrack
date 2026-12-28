import SwiftUI
import TripCore

struct PlacePicker: View {
    @ObservedObject var plan: Planner
    @ObservedObject var atlas: Atlas
    let tripCity: String
    let addToDay: Bool
    @Binding var locating: Place?
    @State private var text = ""
    @State private var open = false
    @State private var beforeID: String?
    @State private var draft: Hit?
    @State private var manual = false
    @State private var manualTarget: Place?
    @State private var pickedForTarget: Hit?
    @FocusState private var focused: Bool
    var matches: [Place] {
        plan.library.filter { text.isEmpty || ($0.name + $0.city + $0.address).localizedCaseInsensitiveContains(text) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.slate)
                TextField(addToDay ? "搜索途经点或收藏" : "搜索地点", text: $text)
                    .textFieldStyle(.plain).focused($focused).onSubmit { run() }
                    .onChange(of: focused) { _, focused in if focused { open = true } }
                    .onChange(of: text) { _, _ in atlas.resetSearch() }
                if open {
                    Button {
                        finish()
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.slate)
                    }.buttonStyle(.plain)
                }
                Button("搜索") { run() }.buttonStyle(.plain).foregroundStyle(Color.lagoon)
            }.padding(12).panel(10).contentShape(Rectangle()).onTapGesture {
                open = true
                focused = true
            }
            if open {
                if let beforeID, addToDay {
                    Label("插在「" + plan.stopTitle(beforeID) + "」之前", systemImage: "arrow.turn.down.right").font(
                        .subheadline
                    ).foregroundStyle(Color.lagoon)
                }
                if let p = locating {
                    Text("为「\(p.name)」选择位置，更新所有引用此地点的旅行").font(.caption).foregroundStyle(Color.ember)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if locating == nil && !matches.isEmpty {
                            Text("本地地点库").font(.caption.bold()).foregroundStyle(Color.slate)
                            ForEach(matches.prefix(6)) { p in
                                row(p.name, p.city + " · " + p.category, addToDay ? "加入" : "收藏") {
                                    if plan.places.contains(where: { $0.id == p.id }) {
                                        if addToDay { plan.add(p, before: beforeID) } else { plan.toast("已收藏") }
                                    } else {
                                        plan.perform("已收藏") {
                                            _ = try plan.store.savePlaceAndSchedule(
                                                trip: plan.tripID, name: p.name, city: p.city, category: p.category,
                                                address: p.address,
                                                point: nil, day: addToDay ? plan.dayID : nil, before: beforeID,
                                                merge: p.id)
                                        }
                                    }
                                    finish()
                                }.draggable("place/" + p.id)
                            }
                        }
                        if atlas.searching { Text("正在查询 \(atlas.provider)…").foregroundStyle(Color.slate) }
                        if !atlas.searchMessage.isEmpty { Text(atlas.searchMessage).foregroundStyle(Color.ember) }
                        ForEach(atlas.hits) { hit in
                            row(hit.name, hit.address, locating != nil ? "确认位置" : "选择") {
                                if let p = locating {
                                    if plan.perform(
                                        "位置已确认", { try plan.store.locate(p.id, point: hit.point, address: hit.address) }
                                    ) {
                                        finish()
                                    }
                                } else {
                                    draft = hit
                                    manual = true
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(
                    height: min(
                        193, CGFloat(atlas.hits.count + (locating == nil ? min(6, matches.count) : 0)) * 52 + 30))
                HStack {
                    if locating == nil {
                        Button("手动添加") {
                            draft = nil
                            manual = true
                        }.buttonStyle(.plain)
                    } else {
                        Button("输入高德坐标") { manualTarget = locating }.buttonStyle(.plain)
                    }
                    Spacer()
                    Text(atlas.provider).font(.caption).foregroundStyle(Color.slate)
                    if let url = Navigation.search(tripCity + " " + text), !text.isEmpty {
                        Link("在高德查看", destination: url)
                    }
                }.foregroundStyle(Color.lagoon)
            }
        }
        .sheet(isPresented: $manual) {
            PlaceForm(
                plan: plan, initial: draft?.name ?? text, city: tripCity, address: draft?.address ?? "",
                point: draft?.point,
                addToDay: addToDay, after: finish, initialBefore: beforeID)
        }
        .sheet(item: $manualTarget) { place in
            ManualCoordinate(plan: plan, place: place, after: finish)
        }
        .confirmationDialog(
            "把地图上选中的位置绑定到当前地点？这会更新所有旅行中的同一地点。",
            isPresented: Binding(
                get: { pickedForTarget != nil }, set: { if !$0 { pickedForTarget = nil } }), presenting: pickedForTarget
        ) { hit in
            Button("确认更新") {
                if let place = locating,
                    plan.perform("位置已更新", { try plan.store.locate(place.id, point: hit.point, address: "") })
                {
                    finish()
                }
            }
            Button("取消", role: .cancel) {}
        }
        .onChange(of: plan.insertion?.id) { _, _ in
            guard addToDay, let intent = plan.insertion else { return }
            locating = nil
            text = ""
            beforeID = intent.before
            open = true
            focused = true
        }
        .onChange(of: locating, initial: true) { _, p in
            if let p {
                text = p.name
                open = true
                focused = true
                Task {
                    await Task.yield()
                    run()
                }
            }
        }
        .onChange(of: plan.dayID) { _, _ in finish() }
        .onDisappear { atlas.resetSearch() }
        .onChange(of: atlas.manualPin?.id) { _, id in
            guard id != nil, let hit = atlas.manualPin else { return }
            if locating != nil {
                pickedForTarget = hit
            } else {
                draft = hit
                manual = true
            }
            atlas.manualPin = nil
        }
    }
    func row(_ name: String, _ description: String, _ action: String, _ work: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).lineLimit(1).fontWeight(.medium)
                Text(description).lineLimit(1).font(.caption).foregroundStyle(Color.slate)
            }
            Spacer()
            Button(action, action: work)
        }.padding(.vertical, 3)
    }
    func run() {
        open = true
        let query = text
        let city = locating?.city ?? tripCity
        Task { await atlas.search(query, city: city) }
    }
    func finish() {
        beforeID = nil
        focused = false
        open = false
        text = ""
        locating = nil
        atlas.resetSearch()
    }
}

struct ManualCoordinate: View {
    @ObservedObject var plan: Planner
    let place: Place
    let after: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var longitude = ""
    @State private var latitude = ""
    @State private var error = ""
    @State private var checked = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("定位 · " + place.name).font(.title2.bold())
            Text("仅填写你已核实的 GCJ-02 坐标。它可以用于高德路线链接，不会作为 Apple 地图坐标展示。").foregroundStyle(Color.slate).fixedSize(
                horizontal: false, vertical: true)
            HStack {
                TextField("经度，例如 118.79", text: $longitude)
                TextField("纬度，例如 32.06", text: $latitude)
            }
            Toggle("已确认经纬度和地点入口，更新所有旅行中的此地点", isOn: $checked)
            if !error.isEmpty { Text(error).foregroundStyle(Color.ember) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存位置") {
                    guard let x = Double(longitude), let y = Double(latitude), (-180...180).contains(x),
                        (-90...90).contains(y)
                    else {
                        error = "坐标格式有误"
                        return
                    }
                    do {
                        try plan.store.locate(place.id, point: Point(y, x, "GCJ02", "manual-confirmed"), address: "")
                        try plan.refresh()
                        after()
                        dismiss()
                    } catch { self.error = "保存失败，请刷新后再试" }
                }.disabled(!checked).buttonStyle(Primary())
            }
        }.padding(24).frame(width: 440).textFieldStyle(.roundedBorder)
    }
}

struct PlaceForm: View {
    @ObservedObject var plan: Planner
    @State var initial: String
    @State var city: String
    @State var address: String
    var point: Point?
    let addToDay: Bool
    let after: () -> Void
    var initialBefore: String? = nil
    @State private var category = "景点"
    @State private var before = ""
    @State private var message = ""
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(addToDay ? "加入第 \(plan.dayNumber) 天" : "收藏地点").font(.title2.bold())
            TextField("名称", text: $initial)
            TextField("城市", text: $city)
            TextField("地址或入口提示", text: $address)
            Picker("类别", selection: $category) {
                ForEach(["景点", "机位", "美食", "咖啡", "住宿", "停车", "交通", "购物", "其他"], id: \.self) { Text($0) }
            }
            if let p = point {
                Text("\(p.source) · \(p.system) · \(p.latitude, specifier:"%.5f"), \(p.longitude, specifier:"%.5f")")
                    .font(.caption)
            } else {
                Text("暂未定位。加入行程后仍可补充位置。").font(.caption).foregroundStyle(Color.slate)
            }
            if addToDay {
                Picker("放在", selection: $before) {
                    Text("当天最后").tag("")
                    ForEach(plan.stops) { s in Text(plan.stopTitle(s.id) + "之前").tag(s.id) }
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.ember) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(addToDay ? "添加途经点" : "收藏") {
                    do {
                        let id = try plan.store.savePlaceAndSchedule(
                            trip: plan.tripID, name: initial, city: city, category: category,
                            address: address, point: point, day: addToDay ? plan.dayID : nil,
                            before: before.isEmpty ? nil : before)
                        try plan.refresh()
                        if addToDay { plan.selected = id }
                        plan.toast("地点已保存")
                        after()
                        dismiss()
                    } catch let e as TripError { message = e.errorDescription ?? "请检查输入" } catch {
                        message = "保存失败，请检查地点和日期"
                    }
                }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
        }.textFieldStyle(.roundedBorder).padding(24).frame(width: 440).onAppear { before = initialBefore ?? "" }
    }
}
struct LibraryView: View {
    @ObservedObject var plan: Planner
    @ObservedObject var atlas: Atlas
    @State private var query = ""
    @State private var removal: Place?
    @State private var locating: Place?
    @State private var tripOnly = false
    @State private var showSearch = false
    @State private var selectedLayer = ""
    private var source: [Place] { tripOnly ? plan.places : plan.library }
    var filtered: [Place] {
        source.filter { p in
            (selectedLayer.isEmpty || p.layer == selectedLayer)
                && (query.isEmpty || (p.city + p.name + p.category + p.address).localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("收藏").font(.title2.bold())
                Picker("范围", selection: $tripOnly) {
                    Text("全部收藏").tag(false)
                    Text("本次旅行").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer()
                TextField("搜索收藏", text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
                Button(showSearch ? "收起搜索" : "收藏地点", systemImage: showSearch ? "xmark" : "plus") {
                    showSearch.toggle()
                    if !showSearch { locating = nil }
                }.buttonStyle(Primary())
            }
            if showSearch || locating != nil {
                PlacePicker(
                    plan: plan, atlas: atlas, tripCity: plan.day?.city ?? plan.cities.first?.name ?? "",
                    addToDay: false, locating: $locating)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach([""] + Set(source.map(\.layer)).sorted(), id: \.self) { name in
                        Button {
                            selectedLayer = name
                        } label: {
                            Text(name.isEmpty ? "全部 \(source.count)" : name).font(.callout.weight(.medium)).padding(
                                .horizontal, 10
                            ).frame(height: 28)
                                .foregroundStyle(selectedLayer == name ? Color.lagoon : Color.slate)
                                .background(selectedLayer == name ? Color.tide : Color.clear, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            }.onChange(of: tripOnly) { _, _ in selectedLayer = "" }
            ScrollView {
                if filtered.isEmpty { EmptyPanel(icon: "bookmark", title: "还没有匹配的地点", hint: "搜索地点，或者在待确认区选择攻略中的候选。") }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 246), spacing: 14)], spacing: 14) {
                    ForEach(filtered) { place in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(place.category).pill()
                                if !place.address.isEmpty {
                                    Text(place.city).font(.callout).foregroundStyle(Color.slate)
                                }
                                Spacer()
                                Menu {
                                    Button("重新定位") { locating = place }
                                    if plan.places.contains(where: { $0.id == place.id }) {
                                        Button("从本次旅行移除", role: .destructive) { removal = place }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                }.menuStyle(.borderlessButton).fixedSize()
                            }
                            Text(place.name).font(.headline).lineLimit(1)
                            Text(place.address.isEmpty ? place.city : place.address).font(.caption).foregroundStyle(
                                Color.slate
                            ).lineLimit(1)
                            HStack {
                                if place.point == nil {
                                    Button("补充位置") { locating = place }.buttonStyle(.plain).foregroundStyle(
                                        Color.lagoon)
                                } else {
                                    Image(systemName: "checkmark.circle").foregroundStyle(Color.lagoon).help("已核实位置")
                                }
                                Spacer()
                                Menu("加入行程") {
                                    ForEach(plan.days) { d in
                                        Button(d.date + " " + d.city) { plan.add(place, day: d.id) }
                                    }
                                }.fixedSize().disabled(plan.days.isEmpty)
                            }
                        }.padding(15).panel()
                    }
                }
            }
        }.padding(23)
            .confirmationDialog(
                "从本次旅行移除？全部收藏中会保留。", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                presenting: removal
            ) { p in
                Button("确认移除", role: .destructive) {
                    plan.perform("已从本次旅行移除") { try plan.store.unfavorite(p.id, trip: plan.tripID) }
                }
                Button("返回", role: .cancel) {}
            }
    }
}
