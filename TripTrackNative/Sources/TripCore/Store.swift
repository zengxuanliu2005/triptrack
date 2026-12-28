import Foundation
import GRDB
import SQLite3

let nowSQL = "strftime('%Y-%m-%dT%H:%M:%fZ','now')"
let stamp = "sync_version=sync_version+1, updated_at=\(nowSQL), device_id=(SELECT id FROM local_device)"
let device = "(SELECT id FROM local_device)"
let active = "deleted_at IS NULL"
func freshID() -> String { UUID().uuidString }
func single(_ db: Database) throws { try require(db.changesCount == 1, "内容已变化，请刷新后重试") }

package final class Store {
    let agent: Bool
    let main: DatabaseQueue
    let staging: DatabaseQueue
    package let directory: URL
    package var inbox: URL { directory.appendingPathComponent("Inbox", isDirectory: true) }

    package static var defaultHome: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TripTrack", isDirectory: true)
    }

    // Approval logic can run on two in-memory copies. No preview touches either live database.
    init(previewOf source: Store) throws {
        try require(!source.agent, "只允许 Mac 预览")
        agent = false
        directory = source.directory
        var config = Configuration()
        config.foreignKeysEnabled = true
        main = try DatabaseQueue(configuration: config)
        staging = try DatabaseQueue(configuration: config)
        try source.main.backup(to: main)
        try source.staging.backup(to: staging)
    }

    package init(home: URL = Store.defaultHome, agent: Bool = false) throws {
        self.agent = agent
        directory = home
        let fm = FileManager.default
        if !agent {
            try fm.createDirectory(
                at: home.appendingPathComponent("Inbox/Processed"), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
        let path = home.appendingPathComponent("triptrack.sqlite")
        let pending = home.appendingPathComponent("staging.sqlite")
        for file in [path, pending] {
            for suffix in ["", "-wal", "-shm"] {
                let target = file.path + suffix
                if let info = try? fm.attributesOfItem(atPath: target) {
                    try require(
                        info[.type] as? FileAttributeType == .typeRegular && (info[.referenceCount] as? Int ?? 1) == 1,
                        "数据库路径必须指向独立的本地文件")
                }
            }
        }
        func open(_ url: URL, readonly: Bool) throws -> DatabaseQueue {
            var config = Configuration()
            config.readonly = readonly
            config.foreignKeysEnabled = true
            config.busyMode = .timeout(4)
            if !readonly { config.journalMode = .wal }
            let q = try DatabaseQueue(path: url.path, configuration: config)
            try q.writeWithoutTransaction { db in
                if readonly {
                    try db.execute(sql: "PRAGMA query_only=ON")
                    try require(sqlite3_db_readonly(db.sqliteConnection, "main") == 1, "CLI 拒绝非只读主库")
                } else {
                    var persistent: Int32 = 1
                    let rc = sqlite3_file_control(db.sqliteConnection, "main", SQLITE_FCNTL_PERSIST_WAL, &persistent)
                    try require(rc == SQLITE_OK, "不能保留 WAL 辅助文件")
                }
            }
            return q
        }
        if agent {
            try require(fm.fileExists(atPath: path.path) && fm.fileExists(atPath: pending.path), "请先启动 Mac 端建立旅行库")
        }
        main = try open(path, readonly: agent)
        if !agent {
            try main.write { db in
                try Schema.install(db)
                try db.execute(
                    sql: "CREATE TABLE IF NOT EXISTS journey_meta(key TEXT PRIMARY KEY NOT NULL,body BLOB NOT NULL)")
            }
        } else {
            try main.read { db in try require(try Int.fetchOne(db, sql: "PRAGMA user_version") == 1, "主库版本不匹配") }
        }
        staging = try open(pending, readonly: false)
        if !agent { try staging.write { try Schema.staging($0) } }
    }

    package func trips() throws -> [Trip] {
        try main.read { try Trip.fetchAll($0, sql: "SELECT * FROM trips WHERE \(active) ORDER BY start_date,uuid") }
    }
    package func days(_ trip: String) throws -> [Day] {
        try main.read {
            try Day.fetchAll(
                $0,
                sql: """
                    SELECT d.*, COALESCE((SELECT group_concat(name,' · ') FROM (
                      SELECT c.name FROM day_destinations x JOIN trip_destinations c ON x.destination_id=c.uuid
                      WHERE x.day_id=d.uuid AND x.deleted_at IS NULL AND c.deleted_at IS NULL ORDER BY x.position
                    )),'') AS city FROM trip_days d WHERE d.trip_id=? AND d.deleted_at IS NULL ORDER BY d.date
                    """, arguments: [trip])
        }
    }
    package func members(_ trip: String) throws -> [Member] {
        try main.read {
            try Member.fetchAll(
                $0, sql: "SELECT * FROM trip_members WHERE trip_id=? AND \(active) ORDER BY display_order",
                arguments: [trip])
        }
    }
    package func destinations(_ trip: String) throws -> [Destination] {
        try main.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT d.*,COALESCE(
                      NULLIF((SELECT count(*) FROM day_destinations WHERE destination_id=d.uuid AND \(active)),0),
                      (SELECT json_extract(preferences, '$.destinationDays[' || d.position || ']')
                         FROM trips WHERE uuid=d.trip_id),1) AS n
                    FROM trip_destinations d WHERE trip_id=? AND \(active) ORDER BY position
                    """, arguments: [trip]
            ).map { Destination($0["name"], days: $0["n"], timezone: $0["timezone"]) }
        }
    }
    package func places(_ trip: String? = nil, query: String = "") throws -> [Place] {
        try main.read { db in
            let filter =
                trip == nil
                ? ""
                : " AND EXISTS (SELECT 1 FROM trip_places t WHERE t.place_id=p.uuid AND t.trip_id=? AND t.deleted_at IS NULL)"
            var args: StatementArguments = [query]
            if let trip { args += [trip] }
            let facts = try Row.fetchAll(db, sql: "SELECT key,body FROM journey_meta WHERE key LIKE 'highlights/%'")
            let details = try Dictionary(
                uniqueKeysWithValues: facts.map { row -> (String, [String]) in
                    let id: String = row["key"]
                    let data: Data = row["body"]
                    return (id, try JSONDecoder().decode([String].self, from: data))
                })
            return try Place.fetchAll(
                db,
                sql: """
                    SELECT p.* FROM places p WHERE p.deleted_at IS NULL
                    AND instr(lower(p.name||p.city||p.address||p.category),lower(?))>0 \(filter)
                    ORDER BY p.city,p.name,p.uuid
                    """, arguments: args
            ).map { p in
                var place = p
                place.highlights = details["highlights/" + p.id]
                return place
            }
        }
    }
    package func stops(day: String) throws -> [Stop] {
        try main.read { try Self.ordered($0, day: day) }
    }
    static func ordered(_ db: Database, day: String) throws -> [Stop] {
        try Stop.fetchAll(
            db, sql: "SELECT * FROM itinerary_items WHERE day_id=? AND \(active) ORDER BY position COLLATE BINARY,uuid",
            arguments: [day]
        ).map { row in
            var item = row
            if item.bookingId == nil { item.originType = nil }
            return item
        }
    }
    static func checkTrip(_ db: Database, _ id: String) throws {
        try require(
            try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM trips WHERE uuid=? AND \(active))", arguments: [id])
                == true, "找不到旅行")
    }
    package func saveTrip(
        id: String? = nil, name: String, start: String, end: String,
        cities: [Destination], members: [String], currency: String = "CNY"
    ) throws -> String {
        let name = try clean(name)
        let dates = try Dates.strings(start, end)
        let people = try members.map { try clean($0, 40) }
        try require(!cities.isEmpty && cities.count <= 100, "至少需要一个目的地")
        try require(!people.isEmpty && people.count <= 100 && Set(people).count == people.count, "同行人需要填写且不能重名")
        try require(currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil, "请填写三字母币种代码")
        for c in cities {
            _ = try clean(c.name)
            try require(TimeZone(identifier: c.timezone) != nil && (1...366).contains(c.days), "城市天数或时区无效")
        }
        try require(dates.isEmpty || dates.count == cities.reduce(0) { $0 + $1.days }, "各城市停留天数之和须与旅行天数相同")
        let trip = id ?? freshID()
        let tz = cities[0].timezone
        let lengths = String(decoding: try JSONEncoder().encode(cities.map(\.days)), as: UTF8.self)
        try main.write { db in
            if id == nil {
                try db.execute(
                    sql:
                        "INSERT INTO trips(uuid,device_id,name,start_date,end_date,timezone,base_currency,preferences) VALUES(?,\(device),?,?,?,?,?,json_object('destinationDays',json(?)))",
                    arguments: [trip, name, dates.first, dates.last, tz, currency, lengths])
            } else {
                try db.execute(
                    sql:
                        "UPDATE trips SET name=?,start_date=?,end_date=?,timezone=?,base_currency=?,preferences=json_set(preferences,'$.destinationDays',json(?)),\(stamp) WHERE uuid=? AND \(active)",
                    arguments: [name, dates.first, dates.last, tz, currency, lengths, trip])
                try single(db)
            }
            let old = try Row.fetchAll(
                db, sql: "SELECT uuid,date FROM trip_days WHERE trip_id=? AND \(active) ORDER BY date",
                arguments: [trip])
            // A shifted date range keeps Day N's identity. If a removed day has data,
            // fail the whole edit rather than silently orphaning it.
            for row in old.dropFirst(dates.count) {
                let d: String = row["uuid"]
                for table in ["itinerary_items", "notes", "expenses"] {
                    try require(
                        try Int.fetchOne(
                            db, sql: "SELECT count(*) FROM \(table) WHERE day_id=? AND \(active)", arguments: [d]) == 0,
                        "缩短日期前请先处理被移除日期的安排和记录")
                }
                try db.execute(sql: "UPDATE trip_days SET deleted_at=\(nowSQL),\(stamp) WHERE uuid=?", arguments: [d])
            }
            for table in ["day_destinations", "trip_destinations"] {
                try db.execute(
                    sql: "UPDATE \(table) SET deleted_at=\(nowSQL),\(stamp) WHERE trip_id=? AND \(active)",
                    arguments: [trip])
            }
            var allocation = [(String, String)]()
            for (i, c) in cities.enumerated() {
                let cid = freshID()
                let first = allocation.count
                try db.execute(
                    sql: """
                        INSERT INTO trip_destinations(uuid,device_id,trip_id,name,position,arrival_date,departure_date,timezone)
                        VALUES(?,\(device),?,?,?,?,?,?)
                        """,
                    arguments: [
                        cid, trip, try clean(c.name), i, dates.isEmpty ? nil : dates[first],
                        dates.isEmpty ? nil : dates[first + c.days - 1], c.timezone,
                    ])
                if !dates.isEmpty { allocation += Array(repeating: (cid, c.timezone), count: c.days) }
            }
            let reverse = !old.isEmpty && !dates.isEmpty && start > (old[0]["date"] as String)
            for i in (reverse ? Array(dates.indices.reversed()) : Array(dates.indices)) {
                let (cid, zone) = allocation[i]
                let d: String = i < old.count ? old[i]["uuid"] : freshID()
                if i < old.count {
                    try db.execute(
                        sql:
                            "UPDATE trip_days SET date=?,timezone=?,\(stamp) WHERE uuid=? AND (date!=? OR timezone!=?)",
                        arguments: [dates[i], zone, d, dates[i], zone])
                } else {
                    try db.execute(
                        sql: "INSERT INTO trip_days(uuid,device_id,trip_id,date,timezone) VALUES(?,\(device),?,?,?)",
                        arguments: [d, trip, dates[i], zone])
                }
                try db.execute(
                    sql:
                        "INSERT INTO day_destinations(uuid,device_id,trip_id,day_id,destination_id,position) VALUES(?,\(device),?,?,?,0)",
                    arguments: [freshID(), trip, d, cid])
            }
            let existing = try Member.fetchAll(
                db, sql: "SELECT * FROM trip_members WHERE trip_id=? AND \(active)", arguments: [trip])
            for member in existing where !people.contains(member.name) {
                let count = try Int.fetchOne(
                    db,
                    sql:
                        "SELECT (SELECT count(*) FROM expenses WHERE payer_id=?)+(SELECT count(*) FROM expense_splits WHERE member_id=?)",
                    arguments: [member.id, member.id])
                try require(count == 0, "成员已有账单，请保留原姓名")
                try db.execute(
                    sql: "UPDATE trip_members SET deleted_at=\(nowSQL),\(stamp) WHERE uuid=?", arguments: [member.id])
            }
            for (i, n) in people.enumerated() {
                if let old = existing.first(where: { $0.name == n }) {
                    try db.execute(
                        sql:
                            "UPDATE trip_members SET is_owner=?,display_order=?,\(stamp) WHERE uuid=? AND display_order!=?",
                        arguments: [i == 0, i, old.id, i])
                } else {
                    try db.execute(
                        sql:
                            "INSERT INTO trip_members(uuid,device_id,trip_id,name,is_owner,display_order) VALUES(?,\(device),?,?,?,?)",
                        arguments: [freshID(), trip, n, i == 0, i])
                }
            }
        }
        return trip
    }

    package func archive(_ trip: String, archived: Bool) throws {
        try main.write { db in
            try db.execute(
                sql: "UPDATE trips SET status=?,\(stamp) WHERE uuid=? AND \(active)",
                arguments: [archived ? "archived" : "planning", trip])
            try single(db)
        }
    }
}
