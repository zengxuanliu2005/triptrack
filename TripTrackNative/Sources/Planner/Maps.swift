import MapKit
import SwiftUI
import TripCore

struct Hit: Identifiable {
    let id = UUID()
    let name: String
    let address: String
    let point: Point
    var locality: String = ""
    var providerID: String = ""
}
struct Pin: Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    let point: Point
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
    }
}
struct Pair: Hashable {
    let a, b: Point
    let mode: Mode
    let city: String
}
struct Estimate {
    let leg: Leg
    let geometry: MKPolyline?
    var gaodePath: [[Double]] = []
}
@MainActor
class Atlas: ObservableObject {
    @Published var hits = [Hit]()
    @Published var searching = false
    @Published var searchMessage = ""
    @Published var routeMessage = ""
    @Published var estimates = [String: Estimate]()
    @Published var target: Point?
    @Published var busy = false
    @Published var manualPin: Hit?
    private var recent = [Pair: (Date, Estimate)]()
    private var failuresUntil = [Pair: Date]()
    private var queryID = UUID()
    private var routeID = UUID()
    private var appleSearch: MKLocalSearch?
    private var directions: MKDirections?
    let gaode: Gaode?
    var provider: String { gaode != nil ? "高德地图" : "Apple 地图" }
    init(bridge: Gaode? = nil) {
        gaode = bridge ?? Gaode.configured()
        gaode?.pick = { [weak self] p in self?.selectPin(p) }
    }
    func compatible(_ point: Point) -> Bool {
        gaode != nil ? point.system == "GCJ02" : point.system != "GCJ02"
    }
    func selectPin(_ p: Point) {
        manualPin = Hit(name: "地图选点", address: "", point: p)
    }

    func resetSearch() {
        queryID = UUID()
        appleSearch?.cancel()
        hits = []
        searchMessage = ""
        searching = false
    }
    func search(_ text: String, city: String) async {
        resetSearch()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let nonce = queryID
        searching = true
        defer { if queryID == nonce { searching = false } }
        do {
            let results: [Hit]
            if let gaode {
                results = try await gaode.search(text, city: city)
            } else {
                let req = MKLocalSearch.Request()
                req.naturalLanguageQuery = PlaceQuery.words(city: city, name: text)
                req.resultTypes = [.address, .pointOfInterest]
                let search = MKLocalSearch(request: req)
                appleSearch = search
                let response = try await search.start()
                results = response.mapItems.prefix(10).compactMap { result in
                    let coord = result.placemark.coordinate
                    guard CLLocationCoordinate2DIsValid(coord) else { return nil }
                    return Hit(
                        name: result.name ?? text, address: result.placemark.title ?? "",
                        point: Point(coord.latitude, coord.longitude, "MapKit", "MKLocalSearch"),
                        locality: result.placemark.locality ?? "")
                }
            }
            guard nonce == queryID else { return }
            hits = results
            if results.isEmpty { searchMessage = "没有找到匹配地点，可修改关键词或在地图上选点" }
            if let first = results.first { target = first.point }
        } catch {
            if nonce == queryID { searchMessage = "地图搜索暂不可用，可以先收藏名称，联网后再定位。" }
        }
    }

    func cached(_ pair: Pair) -> Estimate? {
        guard let (when, value) = recent[pair], Date().timeIntervalSince(when) < 600 else { return nil }
        return value
    }

    func measure(_ pair: Pair) async throws -> Estimate {
        if let value = cached(pair) { return value }
        if let until = failuresUntil[pair], until > Date() { throw TripError("路段暂不可用") }
        let result: Estimate
        if let gaode {
            result = try await gaode.measure(pair)
        } else {
            let req = MKDirections.Request()
            func makeItem(_ point: Point) -> MKMapItem {
                MKMapItem(
                    placemark: MKPlacemark(
                        coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)))
            }
            req.source = makeItem(pair.a)
            req.destination = makeItem(pair.b)
            switch pair.mode {
            case .walk: req.transportType = .walking
            case .drive, .taxi: req.transportType = .automobile
            case .transit: req.transportType = .transit
            }
            let service = MKDirections(request: req)
            directions = service
            if pair.mode == .transit {
                let eta = try await service.calculateETA()
                result = Estimate(
                    leg: Leg(minutes: max(1, Int(ceil(eta.expectedTravelTime / 60))), meters: Int(eta.distance)),
                    geometry: nil)
            } else {
                guard let line = try await service.calculate().routes.first else { throw TripError("未找到道路") }
                result = Estimate(
                    leg: Leg(minutes: max(1, Int(ceil(line.expectedTravelTime / 60))), meters: Int(line.distance)),
                    geometry: line.polyline)
            }
        }
        if recent.count >= 120 { recent.removeAll() }
        recent[pair] = (Date(), result)
        return result
    }

    func resetRoute() {
        routeID = UUID()
        directions?.cancel()
        estimates = [:]
        routeMessage = ""
        busy = false
        gaode?.renderPaths([])
    }
    func route(_ stops: [Stop], places: [Place], city: String, force: Bool = false) async {
        resetRoute()
        let nonce = routeID
        if force {
            recent.removeAll()
            failuresUntil.removeAll()
        }
        busy = true
        defer { if nonce == routeID { busy = false } }
        var unknown = 0
        var failures = 0
        var amapPaths = [[[Double]]]()
        for (a, b) in zip(stops, stops.dropFirst()) {
            guard nonce == routeID && !Task.isCancelled else { return }
            if b.bookedFrom(a) { continue }
            if b.manualFrom == a.id && b.manualMinutes != nil { continue }
            guard let p = places.first(where: { $0.id == a.placeId })?.point, compatible(p),
                let q = places.first(where: { $0.id == b.placeId })?.point, compatible(q)
            else {
                unknown += 1
                continue
            }
            let pair = Pair(a: p, b: q, mode: b.transport, city: city)
            do {
                let value = try await measure(pair)
                guard nonce == routeID && !Task.isCancelled else { return }
                estimates[b.id] = value
                if !value.gaodePath.isEmpty { amapPaths.append(value.gaodePath) }
            } catch {
                guard nonce == routeID && !Task.isCancelled else { return }
                failures += 1
                failuresUntil = failuresUntil.filter { $0.value > Date() }
                failuresUntil[pair] = failuresUntil[pair] ?? Date().addingTimeInterval(60)
            }
        }
        guard nonce == routeID && !Task.isCancelled else { return }
        gaode?.renderPaths(amapPaths)
        routeMessage = [unknown > 0 ? "\(unknown) 段待定位" : nil, failures > 0 ? "\(failures) 段暂未算出，可手填用时" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

struct AtlasView: View {
    @ObservedObject var plan: Planner
    @ObservedObject var atlas: Atlas
    @State private var camera: MapCameraPosition = .automatic
    @State private var picking = false
    let pins: [Pin]
    var previewRows: [Stop]? = nil
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let gaode = atlas.gaode {
                GaodeCanvas(bridge: gaode, pins: pins, selection: plan.selected, target: atlas.target, picking: picking)
            } else {
                MapReader { proxy in
                    Map(position: $camera, interactionModes: [.pan, .zoom]) {
                        ForEach(pins) { pin in
                            Annotation(pin.title, coordinate: pin.coordinate) {
                                Button {
                                    plan.selected = pin.id
                                } label: {
                                    Text("\(pin.number)").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            plan.selected == pin.id ? Color.ember : Color.solidTeal, in: Circle()
                                        )
                                        .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 3, y: 2)
                                }.buttonStyle(.plain)
                            }
                        }
                        ForEach(atlas.hits) { hit in
                            Marker(
                                hit.name,
                                coordinate: .init(latitude: hit.point.latitude, longitude: hit.point.longitude)
                            ).tint(Color.ember)
                        }
                        ForEach(previewRows ?? plan.stops) { item in
                            if let route = atlas.estimates[item.id]?.geometry {
                                MapPolyline(route).stroke(Color.lagoon, lineWidth: 4)
                            }
                        }
                    }.mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                        .mapControls {
                            MapZoomStepper()
                            MapCompass()
                            MapScaleView()
                        }
                        .onTapGesture { location in
                            if picking, let c = proxy.convert(location, from: .local) {
                                atlas.selectPin(Point(c.latitude, c.longitude, "MapKit", "map-pin"))
                                picking = false
                            }
                        }
                }
            }
            VStack(alignment: .trailing, spacing: 9) {
                if !atlas.routeMessage.isEmpty { Text(atlas.routeMessage).font(.caption).padding(9).panel() }
                if atlas.busy { Text("正在查询路程…").padding(8).panel() }
                HStack(spacing: 12) {
                    Text(atlas.provider).font(.caption).foregroundStyle(Color.slate)
                    Divider().frame(height: 16)
                    Button {
                        camera = .automatic
                        atlas.gaode?.fit()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }.help("显示所有地点")
                    if previewRows == nil {
                        Divider().frame(height: 16)
                        Button {
                            picking.toggle()
                        } label: {
                            Label(picking ? "点击地图选点" : "地图选点", systemImage: "mappin.and.ellipse")
                        }
                        .foregroundStyle(picking ? Color.ember : Color.ink)
                    }
                }.buttonStyle(.plain).padding(12).panel()
            }.padding(.trailing, 18).padding(.bottom, 52)
        }
        .onChange(of: pins, initial: true) { _, _ in camera = .automatic }
        .onChange(of: atlas.manualPin?.id) { _, _ in picking = false }
        .onChange(of: atlas.target) { _, point in if let point { center(point) } }
        .onChange(of: plan.selected) { _, id in if let p = pins.first(where: { $0.id == id }) { center(p.point) } }
    }
    func center(_ p: Point) {
        camera = .region(
            MKCoordinateRegion(
                center: .init(latitude: p.latitude, longitude: p.longitude), latitudinalMeters: 1600,
                longitudinalMeters: 1600))
    }
}
