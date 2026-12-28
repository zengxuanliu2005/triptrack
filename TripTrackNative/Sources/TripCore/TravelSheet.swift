import Foundation

/// A portable, script-free copy of the plan. It never contains the database,
/// source documents, booking references, account details or the change log.
package enum TravelSheet {
    private static func html(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    package static func render(
        store: Store, trip: Trip, includeNotes: Bool = false,
        estimate: (Point, Point, Mode, String) -> Leg? = { _, _, _, _ in nil }
    ) throws -> String {
        let days = try store.days(trip.id)
        try require(!days.isEmpty, "请先给旅行安排日期")
        let places = Dictionary(uniqueKeysWithValues: try store.places(trip.id).map { ($0.id, $0) })
        let rides = try store.reservations(trip.id).filter { $0.category == "train" || $0.category == "flight" }
        var jump = ""
        var body = ""
        for (index, day) in days.enumerated() {
            let n = index + 1
            let items = try store.stops(day: day.id)
            var legs = [String: Leg]()
            for (a, b) in zip(items, items.dropFirst()) {
                if let start = places[a.placeId]?.point, let end = places[b.placeId]?.point {
                    legs[b.id] = estimate(start, end, b.transport, day.city)
                }
            }
            let slots = schedule(items, start: day.startMinute, routes: legs)
            jump += "<a href=\"#d\(n)\">D\(n) · \(html(day.city))</a>"
            body += """
                <section id="d\(n)"><header><b>DAY \(n)</b><time>\(html(day.date))</time></header>
                <h2>\(html(day.city))</h2><small>\(html(day.timezone)) · \(Dates.clock(day.startMinute)) 出发 · \(items.count) 站</small>
                """
            // Approved tickets may not have been added to the route yet. Keep their
            // local times visible without exporting the reference, provider or PDF.
            var unscheduled = [(time: String, label: String)]()
            for ride in rides {
                for side in 0...1 where ride.dates[side] == day.date {
                    let scheduled = items.contains { $0.bookingId == ride.id && $0.originType == "booking\(side)" }
                    guard !scheduled else { continue }
                    let placeID = side == 0 ? ride.origin : ride.destination
                    let name = placeID.flatMap { places[$0]?.name } ?? "地点待核实"
                    let label = "\(ride.type)\(ride.labels[side]) · \(name)"
                    unscheduled.append((ride.times[side], label))
                }
            }
            if !unscheduled.isEmpty {
                body += "<aside><b>交通预订 · 未排入路线</b>"
                for ride in unscheduled.sorted(by: { ($0.time, $0.label) < ($1.time, $1.label) }) {
                    body += "<p><time>\(html(ride.time))</time> \(html(ride.label))</p>"
                }
                body += "</aside>"
            } else if items.isEmpty {
                body += "<p>自由安排</p>"
            }
            for (i, s) in slots.enumerated() {
                let item = s.stop
                guard let place = places[item.placeId] else { throw TripError("请刷新行程后再导出") }
                let prior = i > 0 ? places[items[i - 1].placeId] : nil
                if prior != nil {
                    var label = "路程待定"
                    if let leg = s.inbound {
                        let distance = leg.meters.map { " · \($0) 米" } ?? " · 手填"
                        label = "\(leg.minutes) 分钟" + distance
                    }
                    body += "<div class=\"leg\">\(item.transport.title) · \(label)</div>"
                }
                let arrival = s.approximate && item.fixedMinute == nil ? "待定" : Dates.clock(s.arrive)
                let fixed = item.fixedMinute == nil ? "" : " · 固定"
                body += """
                    <article><header><strong>\(arrival)\(fixed)</strong><small>停留 \(item.plannedDuration) 分钟</small></header>
                    <h3>\(i+1). \(html(place.name))</h3>
                    """
                if !place.address.isEmpty { body += "<p>\(html(place.address))</p>" }
                if s.late > 0 {
                    body += "<p class=\"warn\">预计至少迟到 \(s.late) 分钟</p>"
                } else if item.fixedMinute != nil && s.approximate {
                    body += "<p class=\"warn\">需核对前一段路程</p>"
                }
                if includeNotes && !item.note.isEmpty { body += "<p class=\"note\">\(html(item.note))</p>" }
                func link(_ text: String, _ url: URL?) -> String {
                    guard let url, url.scheme == "https" else { return "" }
                    return "<a href=\"\(html(url.absoluteString))\" rel=\"noreferrer\">\(text)</a>"
                }
                if let end = place.point {
                    func route(_ origin: Point?) -> URL? {
                        Navigation.directions(
                            to: end, name: place.name, from: origin, startName: prior?.name ?? "", mode: item.transport
                        ).first { $0.scheme == "https" }
                    }
                    body += link("从当前位置出发", route(nil))
                    if let start = prior?.point { body += link("从上一站出发", route(start)) }
                } else {
                    body += link("在高德搜索地点", Navigation.search(PlaceQuery.words(city: place.city, name: place.name)))
                }
                body += "</article>"
            }
            body += "<a href=\"#top\">回到日期</a></section>"
        }
        return """
            <!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
            <meta name="referrer" content="no-referrer">
            <title>\(html(trip.name)) · TripTrack</title>
            <style>
            *{box-sizing:border-box}body{margin:auto;max-width:650px;padding:20px;background:#f4f6f3;color:#153637;font:16px/1.5 system-ui;overflow-wrap:anywhere}
            h1,h2,h3,p{margin:6px 0}h1{font-size:29px}h2{font-size:25px}h3{font-size:19px}
            b,strong{color:#096e62;font-variant-numeric:tabular-nums}b{letter-spacing:1.5px;font-size:14px}
            small,time,p{color:#506967}header{display:flex;flex-wrap:wrap;justify-content:space-between;gap:6px}
            section{padding:26px 0;border-top:1px solid #d0dfda}article{padding:16px 16px 6px;margin-top:12px;background:white;border-radius:16px;break-inside:avoid}
            a{display:inline-block;color:#00665a;min-height:44px;padding:12px 0;font-weight:600;font-size:14px;margin-right:16px;text-decoration:none}
            nav{margin:14px 0}nav a{background:#d9eeea;padding:12px;margin:0 6px 6px 0;border-radius:10px}
            .leg{margin:12px 18px;border-left:2px dashed #77aba3;padding-left:14px;font-size:14px;color:#325d59}
            .note{white-space:pre-wrap;background:#f7f7f2;padding:8px}.warn{color:#a0430d}
            aside{margin:14px 0;padding:12px 16px 4px;border-left:3px solid #00665a;background:#e6f2ef;break-inside:avoid}
            aside time{font-weight:650;font-variant-numeric:tabular-nums;margin-right:6px}
            @media print{body{background:white;padding:0}a,nav{display:none}section+section{break-before:page}article{border:1px solid #bbb}}
            </style></head><body id="top"><b>TRIPTRACK</b><h1>\(html(trip.name))</h1>
            <p>\(days.count) 天 · 当地时间 · 离线行程单</p><small>仅包含导出时的安排。导航需联网，用时以出发时为准。</small>
            <nav>\(jump)</nav>\(body)</body></html>
            """
    }
}
