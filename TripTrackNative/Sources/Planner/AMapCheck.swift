import AppKit
import TripCore
import WebKit

/// Explicit opt-in smoke test for public places. Never open the user's store.
@MainActor enum AMapCheck {
    static func run() -> Never {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            let bridge: Gaode
            do { bridge = try Gaode.fromKeychain() } catch AMapAccess.Failure.missing {
                report("keychain_missing")
                exit(2)
            } catch AMapAccess.Failure.denied {
                report("keychain_denied")
                exit(2)
            } catch AMapAccess.Failure.invalid {
                report("format_invalid")
                exit(2)
            } catch {
                report("keychain_unavailable")
                exit(2)
            }
            report("keychain_ok")
            DispatchQueue.main.asyncAfter(deadline: .now() + 75) {
                report("time_limit")
                exit(3)
            }
            let view = bridge.web
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "TripTrack · 高德地图自检"
            window.contentView = view
            window.center()
            window.orderFront(nil)
            let success = await check(bridge)
            window.orderOut(nil)
            if !success {
                if let error = try? await view.evaluateJavaScript("window.tripFailure || 'UNAVAILABLE'") as? String,
                    [
                        "INVALID_USER_KEY", "INVALID_USER_SCODE", "INVALID_USER_DOMAIN", "USERKEY_PLAT_NOMATCH",
                        "SERVICE_NOT_AVAILABLE", "USER_DAILY_QUERY_OVER_LIMIT", "CUQPS_HAS_EXCEEDED_THE_LIMIT",
                        "INVALID_USER_SIGNATURE", "INSUFFICIENT_PRIVILEGES", "INVALID_PARAMS", "SERVICE_ERROR",
                        "UNAVAILABLE",
                    ].contains(error)
                {
                    report("sdkerror_" + error)
                }
                report("relayerror_" + (bridge.relay?.failureType ?? "NONE"))
            }
            withExtendedLifetime(window) {
                report("sdk_" + bridge.loadStatus)
                report("forwarded_\(bridge.relay?.completed ?? 0)")
                report("rejected_\(bridge.relay?.rejected ?? 0)")
            }
            exit(success ? 0 : 1)
        }
        RunLoop.main.run()
        exit(3)
    }
    private static func report(_ result: String) {
        print("TT_CHECK " + result)
        fflush(stdout)
    }
    static func check(_ bridge: Gaode) async -> Bool {
        var hits = [Hit]()
        // The AMap listing is titled 总统府. Check the POI ID or an exact name
        // and street address, never an arbitrary substring such as its parking lot.
        for (name, alias, poi, street) in [
            ("南京博物院", "南京博物院", "B001907TGR", "中山东路321号"),
            ("南京总统府", "总统府", "B00190BMRC", "长江路292号"),
        ] {
            do {
                let results = try await bridge.search(alias, city: "南京")
                let qualified = results.filter {
                    ($0.providerID == poi || ($0.name == name || $0.name == alias) && $0.address.contains(street))
                        && abs($0.point.latitude - 32.05) < 0.1 && abs($0.point.longitude - 118.8) < 0.1
                }
                guard
                    let place = qualified.first(where: { $0.providerID == poi })
                        ?? (qualified.count == 1 ? qualified.first : nil)
                else {
                    report(results.isEmpty ? "search_empty" : "search_ambiguous")
                    return false
                }
                hits.append(
                    Hit(
                        name: name, address: place.address, point: place.point, locality: place.locality,
                        providerID: place.providerID))
                report("search_ok")
            } catch {
                report("search_error")
                return false
            }
        }
        let pins = hits.enumerated().map { i, hit in
            Pin(id: String(i), number: i + 1, title: hit.name, point: hit.point)
        }
        bridge.update(pins, selection: nil, target: nil, picking: false)
        do {
            try await verifyPlan(bridge, hits)
        } catch {
            report("plan_incomplete")
            return false
        }
        // Tile completion can lag behind POI/search callbacks. Wait for the
        // actual map view to finish and for both markers and a route overlay.
        var painted = false
        var drawn = false
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            let state =
                try? await bridge.web.evaluateJavaScript(
                    "[window.tripTilesReady===true,document.querySelectorAll('.pin').length>=2 && layers.length>=3]")
                as? [Bool]
            if let state, state.count == 2 {
                painted = state[0]
                drawn = state[1]
            }
            if painted && drawn { break }
        }
        report(painted ? "tiles_ready" : "tiles_unconfirmed")
        report(drawn ? "mapstate_OVERLAY_OK" : "mapstate_OVERLAY_UNCONFIRMED")
        return painted && drawn
    }
    private static func verifyPlan(_ bridge: Gaode, _ hits: [Hit]) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try Store(home: root)
        let id = try store.saveTrip(
            name: "南京地图自检", start: "2027-04-10", end: "2027-04-11",
            cities: [Destination("南京", days: 1), Destination("上海", days: 1)], members: ["我"])
        let plan = try Planner(store: store)
        let atlas = Atlas(bridge: bridge)
        for hit in hits {
            _ = try store.savePlaceAndSchedule(
                trip: id, name: hit.name, city: "南京", category: "景点", address: hit.address, point: hit.point,
                day: plan.dayID, before: nil)
        }
        try plan.refresh()
        try require(plan.stops.count == 2, "选点失败")
        let first = plan.stops[0]
        let second = plan.stops[1]
        for mode in [Mode.walk, .drive] {
            if mode == .drive {
                try store.edit(second, duration: 60, fixed: nil, mode: mode, manual: nil, previous: first.id, note: "")
                try plan.refresh()
            }
            await atlas.route(plan.stops, places: plan.places, city: "南京")
            guard let estimate = atlas.estimates[second.id], let meters = estimate.leg.meters, meters > 0,
                estimate.leg.minutes > 0, estimate.gaodePath.count > 1
            else {
                report(mode.rawValue + "_error")
                throw TripError("路线不完整")
            }
            report("\(mode.rawValue)_ok_\(meters)m_\(estimate.leg.minutes)min")
        }
        let old = schedule(plan.stops, start: 540, routes: atlas.estimates.mapValues(\.leg))
        try store.edit(first, duration: 90, fixed: nil, mode: .walk, manual: nil, previous: nil, note: "")
        try plan.refresh()
        let new = schedule(plan.stops, start: 540, routes: atlas.estimates.mapValues(\.leg))
        try require(new[1].arrive == old[1].arrive + 30, "顺延失败")
        plan.move(plan.stops[1], to: plan.dayID, before: first.id)
        try require(plan.stops.map(\.id) == [second.id, first.id], "改序失败")
        let reversedPins = plan.stops.enumerated().compactMap { i, stop -> Pin? in
            guard let place = plan.place(stop.placeId), let p = place.point else { return nil }
            return Pin(id: stop.id, number: i + 1, title: place.name, point: p)
        }
        bridge.update(reversedPins, selection: nil, target: nil, picking: false)
        await atlas.route(plan.stops, places: plan.places, city: "南京")
        try require(atlas.estimates[first.id] != nil && atlas.estimates[second.id] == nil, "改序后的路线不正确")
        let reopened = try Store(home: root, agent: true)
        try require(try reopened.stops(day: plan.dayID).map(\.id) == [second.id, first.id], "重开失败")
        report("reorder_recalculate_shift_reopen_ok")
        if CommandLine.arguments.contains("--public-route-link"),
            let url = Navigation.amap(
                to: hits[1].point, name: hits[1].name, from: hits[0].point, startName: hits[0].name, mode: .drive)
        {
            print("TT_PUBLIC_ROUTE " + url.absoluteString)
        }
    }
}
