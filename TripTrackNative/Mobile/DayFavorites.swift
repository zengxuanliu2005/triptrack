import MapKit
import SwiftUI
import TripCore

struct SaveFavorite: View {
    @ObservedObject var model: TravelModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var city = ""
    @State private var category = "美食"
    @State private var hits = [MKMapItem]()
    @State private var selected: MKMapItem?
    @State private var searching = false
    @State private var message = ""
    @State private var searchTask: Task<Void, Never>?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("城市", text: $city).onChange(of: city) { _, _ in clear() }
                    HStack {
                        TextField("输入地点名称", text: $query).submitLabel(.search).onSubmit { search() }
                            .onChange(of: query) { _, _ in clear() }
                        Button("搜索") { search() }.buttonStyle(.borderless).disabled(searching || query.isEmpty)
                    }
                    Picker("分类", selection: $category) {
                        ForEach(["美食", "景点", "机位", "咖啡", "住宿", "购物", "其他"], id: \.self) { Text($0) }
                    }
                }
                if searching { ProgressView() }
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                if !hits.isEmpty {
                    Section("选择地点") {
                        ForEach(Array(hits.enumerated()), id: \.offset) { _, hit in
                            Button {
                                selected = hit
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(hit.name ?? query).font(.headline)
                                        Text(hit.placemark.title ?? "").font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if selected === hit { Image(systemName: "checkmark").foregroundStyle(.teal) }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("收藏地点").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("收藏") { save() }.disabled(selected == nil) }
            }
            .onAppear { city = model.day?.city ?? "" }
            .onDisappear { searchTask?.cancel() }
        }
    }
    private func clear() {
        searchTask?.cancel()
        selected = nil
        hits = []
        message = ""
        searching = false
    }
    private func search() {
        clear()
        guard !query.isEmpty else { return }
        searching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = PlaceQuery.words(city: city, name: query)
        searchTask = Task { @MainActor in
            let response = try? await MKLocalSearch(request: request).start()
            guard !Task.isCancelled else { return }
            hits = response?.mapItems ?? []
            if hits.isEmpty { message = "没有搜索结果，请检查网络或更换关键词" }
            searching = false
        }
    }
    private func save() {
        guard let selected, let state = model.state else { return }
        do {
            let c = selected.placemark.coordinate
            let p = try Place.favorite(
                name: selected.name ?? query, city: selected.placemark.locality ?? city, category: category,
                address: selected.placemark.title ?? "", point: Point(c.latitude, c.longitude, "MapKit", "Apple"))
            if model.favorites.contains(where: { $0.name == p.name && $0.point == p.point }) {
                message = "已在想去清单"
                return
            }
            try model.store.collect(state, place: p)
            try model.select(state.plan)
            model.notify("已收藏")
            dismiss()
        } catch { message = (error as? TripError)?.errorDescription ?? "保存失败" }
    }
}

struct FavoriteDetail: View {
    @ObservedObject var model: TravelModel
    let place: Place
    @State private var after = ""
    @State private var destination = ""
    private var targetDay: String { destination.isEmpty ? model.dayID : destination }
    private var rows: [FieldStop] { model.state?.itinerary(targetDay) ?? [] }
    private func dayLabel(_ day: TripCore.Day) -> String {
        let days = model.state?.plan.days ?? []
        let first = days.firstIndex(where: { $0.id == model.dayID }) ?? 0
        let i = days.firstIndex(where: { $0.id == day.id }) ?? 0
        let label = i == first ? "当天  " : i == first + 1 ? "次日  " : ""
        return label + String(day.date.suffix(5)) + " " + day.city
    }
    @Environment(\.dismiss) private var dismiss
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var error = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let coordinate {
                        Map(
                            initialPosition: .region(
                                MKCoordinateRegion(center: coordinate, latitudinalMeters: 950, longitudinalMeters: 950))
                        ) {
                            Marker(place.name, coordinate: coordinate)
                        }.frame(height: 176).listRowInsets(EdgeInsets())
                    }
                    HStack(alignment: .center, spacing: 12) {
                        if let photo = model.thumbnail(for: place) {
                            Image(uiImage: photo).resizable().scaledToFill().frame(width: 72, height: 72).clipShape(
                                RoundedRectangle(cornerRadius: 14))
                        }
                        VStack(alignment: .leading, spacing: 7) {
                            Text(place.name).font(.title2.bold())
                            if let cues = place.highlights { Text(cues.joined(separator: " · ")).font(.subheadline) }
                            Text(
                                [place.city, place.layer, place.address].filter { !$0.isEmpty }.joined(separator: " · ")
                            ).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }.padding(.vertical, 5)
                    if let url = Navigation.search(PlaceQuery.words(city: place.city, name: place.name)) {
                        Link("在高德查看", destination: url)
                    }
                }
                Section {
                    Picker(
                        "日期",
                        selection: Binding(
                            get: { targetDay },
                            set: {
                                destination = $0
                                after = ""
                            })
                    ) {
                        ForEach(model.state?.plan.days ?? []) { day in Text(dayLabel(day)).tag(day.id) }
                    }
                    Picker("插入位置", selection: $after) {
                        Text("当日开头").tag("first")
                        ForEach(rows) { item in Text(item.title + " 之后").tag(item.id) }
                        Text("当日末尾").tag("")
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(.red) }
                }
            }.navigationTitle("地点详情").navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom) {
                    let added = rows.contains(where: place.matches)
                    Button(action: add) {
                        Label(added ? "已加入这一天" : "添加到行程", systemImage: added ? "checkmark" : "plus")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.black)
                            .background(Color.mintBlue, in: Capsule())
                    }.buttonStyle(.plain).disabled(targetDay.isEmpty || added).opacity(added ? 0.55 : 1).padding(
                        .horizontal, 20
                    ).padding(.vertical, 12).background(.bar)
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
                .task {
                    coordinate = await DayPaths.pin(
                        FieldStop(day: model.dayID, title: place.name, address: place.address, point: place.point),
                        city: place.city)
                }
        }
    }
    private func add() {
        guard let state = model.state else { return }
        do {
            try model.store.add(
                state, day: targetDay, title: place.name, place: place,
                after: after.isEmpty || after == "first" ? nil : after, first: after == "first")
            try model.select(state.plan)
            model.notify("已加入 " + (state.plan.days.first { $0.id == targetDay }.map(dayLabel) ?? "行程"))
            dismiss()
        } catch { self.error = (error as? TripError)?.errorDescription ?? "保存失败" }
    }
}
