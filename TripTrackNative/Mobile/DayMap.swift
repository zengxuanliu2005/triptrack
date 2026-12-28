import MapKit
import SwiftUI
import TripCore

struct DayRoute: Equatable {
    let rows: [FieldStop]
    let city: String
    let skipped: Set<String>
    var active: [FieldStop] { rows.filter { !skipped.contains($0.id) } }
}

@MainActor final class DayPaths: ObservableObject {
    @Published private(set) var pins = [String: CLLocationCoordinate2D]()
    @Published private(set) var lines = [String: MKPolyline]()
    @Published private(set) var estimates = [String: Int]()
    @Published private(set) var loading = false
    private(set) var route: DayRoute?
    func load(_ input: DayRoute) async {
        if input != route {
            route = input
            pins = [:]
            lines = [:]
            estimates = [:]
        }
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        let rows = input.active
        for row in rows where pins[row.id] == nil {
            guard !Task.isCancelled else { return }
            let coordinate = await Self.pin(row, city: input.city)
            guard !Task.isCancelled else { return }
            pins[row.id] = coordinate
        }
        for (a, b) in zip(rows, rows.dropFirst()) where estimates[b.id] == nil {
            guard !Task.isCancelled else { return }
            if b.bookedFrom(a) { continue }
            guard let from = pins[a.id], let to = pins[b.id] else { continue }
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
            request.transportType = b.mode == .walk ? .walking : b.mode == .transit ? .transit : .automobile
            let direction = MKDirections(request: request)
            if let result = try? await direction.calculate().routes.first, !Task.isCancelled {
                lines[b.id] = result.polyline
                estimates[b.id] = max(1, Int(ceil(result.expectedTravelTime / 60)))
            } else if b.mode == .transit, !Task.isCancelled, let eta = try? await direction.calculateETA(),
                !Task.isCancelled
            {
                estimates[b.id] = max(1, Int(ceil(eta.expectedTravelTime / 60)))
            }
        }
    }
    static func pin(_ row: FieldStop, city: String) async -> CLLocationCoordinate2D? {
        if let p = row.point, p.valid, p.system != "GCJ02" {
            return CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)
        }
        // Keep AMap coordinates for navigation only. Match an independent MapKit result.
        let query = MKLocalSearch.Request()
        query.naturalLanguageQuery = PlaceQuery.words(city: city, name: row.title)
        guard let response = try? await MKLocalSearch(request: query).start() else { return nil }
        let selected = response.mapItems.filter { candidate in
            let c = candidate.placemark.coordinate
            let name = candidate.name ?? ""
            guard
                PlaceQuery.matchesBranch(
                    city: city, name: row.title, address: row.address, result: name,
                    locality: candidate.placemark.locality ?? "", candidateAddress: candidate.placemark.title ?? "")
            else { return false }
            guard let p = row.point, p.valid else { return true }
            let near =
                CLLocation(latitude: c.latitude, longitude: c.longitude).distance(
                    from: CLLocation(latitude: p.latitude, longitude: p.longitude)) < 2000
            return near
        }
        return selected.count == 1 ? selected.first?.placemark.coordinate : nil
    }
}
