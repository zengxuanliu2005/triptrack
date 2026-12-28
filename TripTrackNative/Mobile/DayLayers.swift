import MapKit
import SwiftUI
import TripCore

private struct LayerQuery: Equatable {
    let window: MapWindow?
    let selected: Set<String>
    let places: [Place]
    let hidden: [FieldStop]
}
struct DayMap: View {
    @ObservedObject var paths: DayPaths
    let route: DayRoute
    let next: String?
    let open: (FieldStop) -> Void
    var favorites: [Place] = []
    var inspect: (Place) -> Void = { _ in }
    @State private var camera: MapCameraPosition = .automatic
    @State private var viewport: MapWindow?
    var expand: ((MKCoordinateRegion?) -> Void)?
    var model: TravelModel?
    var expanded = false
    var seed: MKCoordinateRegion?
    var collapse: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tappedAt: TimeInterval = 0
    @State private var region: MKCoordinateRegion?
    @State private var keepRegion = false

    @State var selection = Set<String>()
    @State private var resolved = [Place: CLLocationCoordinate2D]()
    @State var pick: Place? = nil
    @State private var station: FieldStop?
    @State private var working = false
    private var query: LayerQuery {
        LayerQuery(window: viewport, selected: selection, places: favorites, hidden: route.rows)
    }
    private var visible: [Place] {
        guard expanded, let viewport, !selection.isEmpty else { return [] }
        return viewport.candidates(favorites, categories: selection, excluding: route.rows).filter { p in
            guard let c = resolved[p] else { return false }
            return viewport.contains(c.latitude, c.longitude)
        }
    }
    private var categories: [String] {
        let known = ["美食", "景点", "机位", "咖啡", "住宿", "购物", "其他"]
        return known + Set(favorites.map(\.layer)).subtracting(known).sorted()
    }
    var body: some View {
        VStack(spacing: 0) {
            if expanded {
                HStack {
                    control("chevron.down", "收起地图") { collapse?() }
                    Spacer()
                    Text(route.city.isEmpty ? "地图" : route.city).font(.headline)
                    Spacer()
                    control("scope", "显示全程") { fit() }
                }.padding(.horizontal, 13).padding(.vertical, 6)
            }
            MapReader { proxy in
                ZStack {
                    map
                    if !expanded {
                        VStack(alignment: .trailing) {
                            control("scope", "显示全程") { fit() }
                            Spacer()
                            control("arrow.up.left.and.arrow.down.right", "展开地图") { expand?(region) }
                        }.frame(maxWidth: .infinity, alignment: .trailing).padding(10)
                    }
                    if paths.loading || working {
                        ProgressView().padding(9).background(.regularMaterial, in: Circle()).allowsHitTesting(false)
                    } else if expanded && !selection.isEmpty && visible.isEmpty && pick == nil && station == nil {
                        Text("此区域暂无匹配的收藏").font(.caption).padding(9).background(.regularMaterial, in: Capsule())
                            .allowsHitTesting(false)
                    }
                    if !paths.loading
                        && (paths.pins.count < route.active.count || paths.lines.count < route.active.count - 1)
                    {
                        Text(paths.pins.count < route.active.count ? "部分地点未定位" : "部分路段暂无线路")
                            .font(.caption2).padding(.horizontal, 8).padding(.vertical, 5).background(
                                .regularMaterial, in: Capsule()
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(12)
                            .allowsHitTesting(false)
                    }
                    if let pick, let c = resolved[pick] {
                        bubble(
                            proxy, c, name: pick.name, category: pick.layer,
                            subtitle: pick.address.isEmpty ? pick.city : pick.address, details: pick.highlights ?? [],
                            photo: model?.thumbnail(for: pick)
                        ) {
                            inspect(pick)
                        }.id(pick.id)
                    } else if let station, let c = paths.pins[station.id] {
                        let p = favorites.first { $0.matches(station) }
                        bubble(
                            proxy, c, name: station.title, category: p?.layer ?? "景点",
                            subtitle: station.address.isEmpty ? station.label : station.address,
                            details: p?.highlights ?? [], photo: model?.thumbnail(for: p, station: station.id)
                        ) {
                            open(station)
                        }.id(station.id)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: expanded ? 0 : 21, style: .continuous))
            .padding(.horizontal, expanded ? 0 : 14).padding(.bottom, expanded ? 0 : 8)
            if expanded { filters }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if let seed {
                camera = .region(seed)
                keepRegion = true
            } else if paths.route == route {
                fit()
            }
        }
        .onChange(of: route) { _, _ in
            pick = nil
            station = nil
            keepRegion = false
            fit()
        }
        .onChange(of: paths.pins.count) { _, _ in if !camera.positionedByUser && !keepRegion { fit() } }
        .onChange(of: paths.lines.count) { _, _ in if !camera.positionedByUser && !keepRegion { fit() } }
        .task(id: query) { await refresh() }
    }

    private func bubble(
        _ proxy: MapProxy, _ c: CLLocationCoordinate2D, name: String, category: String, subtitle: String,
        details: [String], photo: UIImage?, action: @escaping () -> Void
    ) -> some View {
        GeometryReader { geo in
            let pt = proxy.convert(c, to: .local) ?? CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let width = min(308, geo.size.width - 22)
            let above = pt.y > 144
            let x = max(width / 2 + 10, min(geo.size.width - width / 2 - 10, pt.x))
            let y = max(54, min(geo.size.height - 54, pt.y + (above ? -94 : 61)))
            let pivot = UnitPoint(x: min(1, max(0, 0.5 + (pt.x - x) / width)), y: above ? 1 : 0)
            PlaceBubble(
                title: name, category: category, subtitle: subtitle, highlights: details, photo: photo, action: action
            )
            .frame(width: width).position(x: x, y: y)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.12, anchor: pivot).combined(with: .opacity))
        }
    }
    private func select(_ place: Place?, _ item: FieldStop?) {
        tappedAt = ProcessInfo.processInfo.systemUptime
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)) {
            station = item
            pick = place
        }
    }
    private var map: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            ForEach(route.rows) { item in
                if paths.route == route, let line = paths.lines[item.id] {
                    MapPolyline(line).stroke(
                        Color.teal, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
            }
            ForEach(visible) { p in
                if let c = resolved[p] {
                    Annotation(p.name, coordinate: c, anchor: .bottom) {
                        Button {
                            select(pick?.id == p.id ? nil : p, nil)
                        } label: {
                            FavoritePin(category: p.layer, active: pick?.id == p.id)
                        }.buttonStyle(.plain).accessibilityLabel(p.name + " " + p.layer)
                    }.annotationTitles(.hidden)
                }
            }
            ForEach(Array(route.rows.enumerated()), id: \.element.id) { i, item in
                if paths.route == route, let c = paths.pins[item.id] {
                    Annotation(item.title, coordinate: c) {
                        Button {
                            select(nil, station?.id == item.id ? nil : item)
                        } label: {
                            Text("\(i+1)").font(.subheadline.bold().monospacedDigit()).foregroundStyle(.black)
                                .frame(width: 30, height: 30).background(
                                    item.id == next ? Color.mintBlue : .white, in: Circle()
                                )
                                .overlay(Circle().stroke(.black.opacity(0.35), lineWidth: 1.5)).shadow(radius: 4)
                        }.buttonStyle(.plain).accessibilityLabel("第 \(i+1) 站，" + item.title)
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .onEnd) { ctx in
            let r = ctx.region
            let window = MapWindow(
                lat: r.center.latitude, lon: r.center.longitude, height: r.span.latitudeDelta,
                width: r.span.longitudeDelta)
            region = r
            viewport = window
            if let station, let pos = paths.pins[station.id], !window.contains(pos.latitude, pos.longitude) {
                self.station = nil
            }
            if let pick, let pos = resolved[pick], !window.contains(pos.latitude, pos.longitude) { self.pick = nil }
        }
        .onTapGesture {
            if ProcessInfo.processInfo.systemUptime - tappedAt > 0.25 { select(nil, nil) }
        }
        .task(id: route.city) {
            if seed == nil && route.active.isEmpty && !route.city.isEmpty {
                let req = MKLocalSearch.Request()
                req.naturalLanguageQuery = route.city
                if let region = try? await MKLocalSearch(request: req).start().boundingRegion, !Task.isCancelled,
                    !camera.positionedByUser
                {
                    camera = .region(region)
                }
            }
        }
    }
    private func fit() {
        guard route == paths.route else { return }
        var rect = MKMapRect.null
        for c in paths.pins.values {
            let pt = MKMapPoint(c)
            rect = rect.union(MKMapRect(x: pt.x - 1500, y: pt.y - 1500, width: 3000, height: 3000))
        }
        for line in paths.lines.values { rect = rect.union(line.boundingMapRect) }
        if !rect.isNull { camera = .rect(rect.insetBy(dx: -rect.width * 0.18, dy: -rect.height * 0.2)) }
    }
    private func control(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.headline).foregroundStyle(.primary).frame(width: 44, height: 44).background(
                .thickMaterial, in: Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                ForEach(categories, id: \.self) { name in
                    let isOn = selection.contains(name)
                    let icon = FavoriteSymbol(name)
                    Button {
                        if !selection.insert(name).inserted { selection.remove(name) }
                        if pick?.layer == name { pick = nil }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: icon.icon).foregroundStyle(isOn ? Color.white : icon.color)
                            Text(name == "住宿" ? "酒店" : name)
                            if isOn { Image(systemName: "checkmark").font(.caption.bold()) }
                        }.font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(height: 39).foregroundStyle(
                                isOn ? Color.white : Color.primary
                            )
                            .background(isOn ? icon.color : Color(uiColor: .secondarySystemBackground), in: Capsule())
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                }
                if !selection.isEmpty {
                    Button("清空") {
                        selection = []
                        pick = nil
                    }.font(.subheadline)
                }
            }.padding(.horizontal, 14).padding(.vertical, 10)
        }.background(.bar)
    }
    private func refresh() async {
        working = false
        guard let window = viewport, !selection.isEmpty else { return }
        do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
        let points = window.candidates(favorites, categories: selection, excluding: route.rows)
        working = true
        defer { if !Task.isCancelled { working = false } }
        var lookedUp = false
        for p in points where resolved[p] == nil {
            guard !Task.isCancelled else { return }
            if p.point == nil || p.point?.system == "GCJ02" {
                if lookedUp {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
                lookedUp = true
            }
            let c = await DayPaths.pin(
                FieldStop(day: "", title: p.name, address: p.address, point: p.point), city: p.city)
            guard !Task.isCancelled else { return }
            guard !Task.isCancelled else { return }
            if let c { resolved[p] = c }
        }
    }
}
