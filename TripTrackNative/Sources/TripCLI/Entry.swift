import Foundation
import TripCore

private let usage = """
    triptrack [--home DIRECTORY] trips list | trips get TRIP
    triptrack [--home DIRECTORY] days list TRIP | itinerary get DAY
    triptrack [--home DIRECTORY] places search TEXT | places get PLACE | wishlist list TRIP
    triptrack [--home DIRECTORY] staging create TRIP SOURCE
    triptrack [--home DIRECTORY] staging add BATCH < candidates.json
    triptrack [--home DIRECTORY] staging validate BATCH | staging status BATCH
    triptrack [--home DIRECTORY] staging submit BATCH REQUEST | staging list TRIP
    triptrack [--home DIRECTORY] mcp | call TOOL < arguments.json
    No command approves a proposal or writes to the main store.
    """

private func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(value), as: UTF8.self))
}
private struct BatchReport: Encodable {
    let batch: Batch
    let items: [ReviewItem]
}
private func run() async throws {
    var args = Array(CommandLine.arguments.dropFirst())
    if args == ["--help"] || args.isEmpty {
        print(usage)
        return
    }
    var home = Store.defaultHome
    if args.first == "--home" {
        guard args.count >= 3, !args[1].isEmpty else { throw TripError(usage) }
        home = URL(fileURLWithPath: args[1], isDirectory: true)
        args.removeFirst(2)
    }
    let store = try Store(home: home, agent: true)
    if args == ["mcp"] {
        await MCP.run(store)
        return
    }
    if args.count == 2 && args.first == "call" {
        var input = Data()
        while let part = try FileHandle.standardInput.read(upToCount: 65536), !part.isEmpty {
            input.append(part)
            try require(input.count <= 1_100_000, "输入过大")
        }
        guard input.count <= 1_100_000, let raw = try JSONSerialization.jsonObject(with: input) as? MCP.Object else {
            throw TripError("需要 JSON 参数")
        }
        let response = try await MCP.call(args[1], raw, store: store)
        let payload = try JSONSerialization.data(
            withJSONObject: response, options: [.sortedKeys, .withoutEscapingSlashes])
        print(String(decoding: payload, as: UTF8.self))
        return
    }
    let name = args.prefix(2).joined(separator: " ")
    let values = Array(args.dropFirst(2))
    func id() throws -> String {
        guard let s = values.first, let uuid = UUID(uuidString: s) else { throw TripError("需要有效的 UUID") }
        return uuid.uuidString
    }
    switch (name, values.count) {
    case ("trips list", 0): try printJSON(store.trips())
    case ("trips get", 1):
        let key = try id()
        guard let t = try store.trips().first(where: { $0.id == key }) else { throw TripError("没有该旅行") }
        try printJSON(t)
    case ("days list", 1): try printJSON(store.days(id()))
    case ("itinerary get", 1): try printJSON(store.stops(day: id()))
    case ("places search", 1): try printJSON(store.places(query: values[0]))
    case ("places get", 1):
        let key = try id()
        guard let p = try store.places().first(where: { $0.id == key }) else { throw TripError("没有该地点") }
        try printJSON(p)
    case ("wishlist list", 1): try printJSON(store.places(id()))
    case ("staging create", 2):
        try printJSON(["batchId": store.createBatch(trip: id(), source: values[1])])
    case ("staging add", 1):
        let key = try id()
        var data = Data()
        while let chunk = try FileHandle.standardInput.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > 1_000_000 { throw TripError("输入不应超过 1 MB") }
        }
        let obj = try JSONSerialization.jsonObject(with: data)
        let inputs = obj as? [Any] ?? [obj]
        let proposals = try inputs.map { obj -> Proposal in
            guard obj is [String: Any] else { throw TripError("请传入 JSON 对象或数组") }
            return try Proposal.decode(JSONSerialization.data(withJSONObject: obj))
        }
        try printJSON(["items": store.propose(batch: key, proposals: proposals)])
    case ("staging validate", 1): try printJSON(store.items(id()))
    case ("staging status", 1): try printJSON(BatchReport(batch: store.batchStatus(id()), items: store.items(id())))
    case ("staging submit", 2): try printJSON(store.submit(batch: id(), request: values[1]))
    case ("staging list", 1): try printJSON(store.batches(id()))
    default: throw TripError(usage)
    }
}

@main struct TripCLIEntry {
    static func main() async throws {
        do { try await run() } catch {
            let description = (error as? TripError)?.errorDescription ?? "输入格式或数据库操作失败，请检查参数和权限"
            let output = try JSONSerialization.data(withJSONObject: ["error": description])
            FileHandle.standardError.write(output + Data([10]))
            exit(1)
        }

    }
}
