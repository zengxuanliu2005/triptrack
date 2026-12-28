import Foundation
import TripCore

/// A local stdio session has the same read-only primary handle as the CLI.
enum MCP {
    typealias Object = [String: Any]
    private static func json<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with: Codec.data(value), options: .fragmentsAllowed)
    }
    private static func spec(_ name: String, _ description: String, _ props: Object, _ required: [String]) -> Object {
        [
            "name": name, "description": description,
            "inputSchema": ["type": "object", "properties": props, "required": required, "additionalProperties": false]
                as Object,
        ]
    }
    static var tools: [Object] {
        let string = ["type": "string"]
        let integer = ["type": "integer"]
        let endpoint: Object = [
            "type": "object", "required": ["name", "city"],
            "properties": ["name": string, "city": string, "address": string, "placeId": string, "beforeId": string],
            "additionalProperties": false,
        ]
        let item: Object = [
            "type": "object", "required": ["kind"],
            "properties": [
                "kind": ["enum": ["place", "move", "booking"]], "city": string, "name": string, "address": string,
                "category": string,
                "duration": integer, "fixedMinute": integer, "placeId": string,
                "highlights": ["type": "array", "items": string, "maxItems": 3] as Object, "dayId": string,
                "itemId": string,
                "beforeId": string,
                "baseVersion": integer,
                "mode": ["enum": ["walk", "drive", "transit", "taxi"]], "url": string, "evidence": string,
                "start": string, "end": string, "reference": string,
                "origin": endpoint, "destination": endpoint, "schedule": ["type": "boolean"],
            ] as Object, "additionalProperties": false,
        ]
        let visit: Object = [
            "type": "object", "required": ["id", "duration"],
            "properties": ["id": string, "duration": integer, "earliest": integer, "latestEnd": integer],
        ]
        return [
            spec("list_trips", "旅行、日期范围和 Mac 当前选中旅行。", [:], []),
            spec(
                "planning_context", "查看一趟旅行的规划要求、日程、已确认预订与全局收藏。city 可选，仅筛选收藏。", ["trip": string, "city": string],
                ["trip"]),
            spec(
                "measure_leg",
                "通过 Apple 地图核对两个公开地点与实际路线。from 和 to 各填 placeId 或 name 和 city。模式为 walk、drive、taxi 或 transit。",
                ["from": ["type": "object"], "to": ["type": "object"], "mode": string], ["from", "to", "mode"]),
            spec(
                "optimize_day", "按真实有向路程分钟数和时间窗求最早结束的可行顺序。start、earliest、latestEnd 是当地零点起分钟数，未知路段填 null。最多 14 站。",
                [
                    "start": integer, "visits": ["type": "array", "items": visit] as Object,
                    "minutes": [
                        "type": "array", "items": ["type": "array", "items": ["type": ["integer", "null"]]] as Object,
                    ] as Object, "first": string, "last": string,
                ], ["start", "visits", "minutes"]),
            spec(
                "submit_plan",
                "提交一套方案到 Mac 预览。每份使用唯一 request。预订类型 hotel、train、flight、rental，start/end 含当地偏移量。schedule=true 提议插入行程。禁止写入未核实坐标。",
                [
                    "trip": string, "title": string, "request": string,
                    "items": ["type": "array", "items": item] as Object,
                ], ["trip", "title", "request", "items"]),
            spec("plan_status", "查看一份方案的审核状态。", ["batch": string], ["batch"]),
        ]
    }
    static func call(_ name: String, _ args: Object, store: Store) async throws -> Any {
        guard let tool = tools.first(where: { $0["name"] as? String == name }),
            let schema = tool["inputSchema"] as? Object,
            let properties = schema["properties"] as? Object, Set(args.keys).isSubset(of: properties.keys)
        else { throw TripError("工具或参数无效") }
        func value(_ field: String) throws -> String {
            guard let s = args[field] as? String, !s.isEmpty else { throw TripError("缺少 " + field) }
            return s
        }
        switch name {
        case "list_trips":
            return try ["trips": json(store.trips()), "selected": store.meta("ui.activeTrip", String.self) ?? ""]
                as Object
        case "planning_context":
            let id = try value("trip")
            let p = try store.plan(id)
            let city = args["city"] as? String ?? ""
            let places = try store.places().filter { city.isEmpty || $0.city.localizedCaseInsensitiveContains(city) }
            let orders = (p.reservations ?? []).map {
                [
                    "name": $0.name, "type": $0.category, "start": $0.start, "end": $0.end, "origin": $0.origin ?? "",
                    "destination": $0.destination ?? "",
                ]
            }
            return try [
                "trip": json(p.trip), "brief": store.meta("brief/" + id, String.self) ?? "",
                "verifiedLegs": try store.routeFacts(id).map { fact in
                    [
                        "from": fact.from, "to": fact.to, "minutes": fact.minutes, "mode": fact.mode,
                        "source": fact.source, "checkedAt": ISO8601DateFormatter().string(from: fact.checkedAt),
                    ] as Object
                },
                "mustVisit": store.meta("must/" + id, [String].self) ?? [], "days": json(p.days),
                "stops": json(p.stops), "tripPlaces": json(p.places), "favorites": json(places), "reservations": orders,
            ] as Object
        case "plan_status":
            let key = try value("batch")
            return try [
                "batch": json(store.batchStatus(key)),
                "items": store.items(key).map {
                    ["id": $0.id, "decision": $0.decision ?? "pending", "issue": $0.issue ?? ""]
                },
            ] as Object
        case "measure_leg": return try await measure(args, store: store)
        case "optimize_day":
            let r = try JSONDecoder().decode(RouteRequest.self, from: JSONSerialization.data(withJSONObject: args))
            return try json(r.solve())
        case "submit_plan":
            guard let list = args["items"] as? [Object] else { throw TripError("items 必须是数组") }
            return try json(
                store.submitJSON(
                    JSONSerialization.data(withJSONObject: list), trip: value("trip"), title: value("title"),
                    request: value("request")))
        default: throw TripError("不提供该操作")
        }
    }
    private static func reply(_ id: Any, _ body: Any, fail: Bool = false) {
        let obj: Object = ["jsonrpc": "2.0", "id": id, fail ? "error" : "result": body]
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: .withoutEscapingSlashes) {
            FileHandle.standardOutput.write(data + Data([10]))
        }
    }
    static func run(_ store: Store) async {
        while let line = readLine() {
            guard line.utf8.count <= 1_100_000,
                let msg = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? Object
            else {
                reply(NSNull(), ["code": -32700, "message": "Invalid JSON or size"] as Object, fail: true)
                continue
            }
            guard let id = msg["id"] else { continue }
            guard msg["jsonrpc"] as? String == "2.0", id is String || id is NSNumber else {
                reply(NSNull(), ["code": -32600, "message": "Invalid request"] as Object, fail: true)
                continue
            }
            let params = msg["params"] as? Object ?? [:]
            switch msg["method"] as? String {
            case "initialize":
                reply(
                    id,
                    [
                        "protocolVersion": "2025-06-18", "capabilities": ["tools": ["listChanged": false]],
                        "serverInfo": ["name": "triptrack", "version": "0.8.2"],
                    ] as Object)
            case "ping": reply(id, Object())
            case "tools/list": reply(id, ["tools": tools])
            case "tools/call":
                do {
                    guard let name = params["name"] as? String else { throw TripError("需要工具名称") }
                    let out = try await call(name, params["arguments"] as? Object ?? [:], store: store)
                    let bytes = try JSONSerialization.data(
                        withJSONObject: out, options: [.sortedKeys, .withoutEscapingSlashes])
                    reply(id, ["content": [["type": "text", "text": String(decoding: bytes, as: UTF8.self)]]])
                } catch {
                    reply(
                        id,
                        [
                            "isError": true,
                            "content": [
                                ["type": "text", "text": (error as? TripError)?.errorDescription ?? "提交失败，请检查数据"]
                            ],
                        ] as Object)
                }
            default: reply(id, ["code": -32601, "message": "Method not found"] as Object, fail: true)
            }
        }
    }
}
