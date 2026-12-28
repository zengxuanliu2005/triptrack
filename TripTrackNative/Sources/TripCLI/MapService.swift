import Foundation
import MapKit
import TripCore

extension MCP {
    private static func locate(_ spec: Object, store: Store) async throws -> MKMapItem {
        let city: String
        let name: String
        var expected: Point?
        var address = ""
        if let id = spec["placeId"] as? String, spec.count == 1,
            let p = try store.places().first(where: { $0.id == id })
        {
            city = p.city
            name = p.name
            expected = p.point
            address = p.address
            if let point = p.point, point.system != "GCJ02" {
                let result = MKMapItem(
                    placemark: MKPlacemark(
                        coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)))
                result.name = p.name
                return result
            }
        } else {
            try require(Set(spec.keys) == ["city", "name"], "请提供唯一收藏编号或城市及地名")
            city = try clean(spec["city"] as? String ?? "")
            name = try clean(spec["name"] as? String ?? "")
        }
        let query = MKLocalSearch.Request()
        query.naturalLanguageQuery = PlaceQuery.words(city: city, name: name)
        let response = try await MKLocalSearch(request: query).start()
        let hits = response.mapItems.filter { hit in
            guard
                PlaceQuery.matchesBranch(
                    city: city, name: name, address: address, result: hit.name ?? "",
                    locality: hit.placemark.locality ?? "", candidateAddress: hit.placemark.title ?? "")
            else { return false }
            guard let expected else { return true }
            let point = hit.placemark.coordinate
            return CLLocation(latitude: expected.latitude, longitude: expected.longitude).distance(
                from: CLLocation(latitude: point.latitude, longitude: point.longitude)) < 2000
        }
        guard hits.count == 1, let hit = hits.first else { throw TripError("地点未匹配或同名，请先明确分店、车站或航站楼") }
        return hit
    }
    static func measure(_ args: Object, store: Store) async throws -> Object {
        guard let from = args["from"] as? Object, let to = args["to"] as? Object,
            let mode = Mode(rawValue: args["mode"] as? String ?? "")
        else { throw TripError("缺少起终点或交通方式") }
        do {
            let start = try await locate(from, store: store)
            let end = try await locate(to, store: store)
            let request = MKDirections.Request()
            request.source = start
            request.destination = end
            request.transportType = mode == .walk ? .walking : mode == .transit ? .transit : .automobile
            let directions = MKDirections(request: request)
            let time: TimeInterval
            let distance: Double
            if mode == .transit {
                let estimate = try await directions.calculateETA()
                time = estimate.expectedTravelTime
                distance = estimate.distance
            } else {
                guard let route = try await directions.calculate().routes.first else { throw TripError("此路段暂无可用路线") }
                time = route.expectedTravelTime
                distance = route.distance
            }
            try require(time.isFinite && time > 0 && distance.isFinite && distance >= 0, "未取得有效的路程信息")
            return [
                "source": "MapKit", "mode": mode.rawValue, "from": start.name ?? "", "to": end.name ?? "",
                "minutes": Int(ceil(time / 60)), "meters": Int(distance.rounded()),
                "checkedAt": ISO8601DateFormatter().string(from: Date()),
            ]
        } catch let e as TripError { throw e } catch { throw TripError("地图暂未提供结果，保留为未知路段") }
    }
}
