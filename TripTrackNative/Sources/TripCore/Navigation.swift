import Foundation

package enum Navigation {
    private static func link(_ base: String, _ pairs: [(String, String)]) -> URL? {
        var url = URLComponents(string: base)
        url?.queryItems = pairs.map { URLQueryItem(name: $0.0, value: $0.1) }
        let escaped = url?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        url?.percentEncodedQuery = escaped
        return url?.url
    }
    package static func search(_ words: String) -> URL? {
        link(
            "https://uri.amap.com/search",
            [("keyword", words), ("view", "map"), ("src", "TripTrack"), ("callnative", "1")])
    }
    /// Ordered choices for a launch attempt. Do not reinterpret a MapKit pin as GCJ-02.
    package static func directions(
        to end: Point, name: String, from start: Point? = nil, startName: String = "", mode: Mode
    ) -> [URL] {
        guard start == nil || start?.system == end.system else { return [] }
        return [
            amap(to: end, name: name, from: start, startName: startName, mode: mode),
            amapWeb(to: end, name: name, from: start, startName: startName, mode: mode),
            apple(to: end, from: start, mode: mode),
        ].compactMap { $0 }
    }
    package static func amap(to end: Point, name: String, from start: Point? = nil, startName: String = "", mode: Mode)
        -> URL?
    {
        guard end.valid, end.system != "MapKit",
            start.map({ $0.valid && $0.system == end.system }) ?? true
        else { return nil }
        let t = mode == .walk ? "2" : (mode == .transit ? "1" : "0")
        var q = [
            ("sourceApplication", "TripTrack"), ("dlat", String(end.latitude)), ("dlon", String(end.longitude)),
            ("dname", name), ("dev", end.system == "GCJ02" ? "0" : "1"), ("m", "0"), ("t", t),
        ]
        if let p = start { q += [("slat", String(p.latitude)), ("slon", String(p.longitude)), ("sname", startName)] }
        return link("iosamap://path", q)
    }
    package static func amapWeb(
        to end: Point, name: String, from start: Point? = nil, startName: String = "", mode: Mode
    ) -> URL? {
        guard end.valid, end.system == "GCJ02", start.map({ $0.system == "GCJ02" && $0.valid }) ?? true else {
            return nil
        }
        func value(_ p: Point, _ s: String) -> String {
            "\(p.longitude),\(p.latitude),\(s.replacingOccurrences(of:",",with:"，"))"
        }
        var q = [
            ("to", value(end, name)), ("mode", mode == .walk ? "walk" : (mode == .transit ? "bus" : "car")),
            ("src", "TripTrack"), ("callnative", "1"),
        ]
        if let start { q.append(("from", value(start, startName))) }
        return link("https://uri.amap.com/navigation", q)
    }
    package static func apple(to end: Point, from start: Point? = nil, mode: Mode) -> URL? {
        guard end.valid, end.system != "GCJ02", start.map({ $0.valid && $0.system != "GCJ02" }) ?? true else {
            return nil
        }
        var q = [
            ("daddr", "\(end.latitude),\(end.longitude)"),
            ("dirflg", mode == .walk ? "w" : (mode == .transit ? "r" : "d")),
        ]
        if let s = start { q.append(("saddr", "\(s.latitude),\(s.longitude)")) }
        return link("https://maps.apple.com/", q)
    }
}
