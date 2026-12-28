import Foundation
import GRDB

extension Store {
    // Only used in a fresh, isolated demo or a test directory. No approvals.
    @discardableResult
    package func makeSample() throws -> String {
        if let existing = try trips().first { return existing.id }
        let cities = [
            Destination("京都", days: 3, timezone: "Asia/Tokyo"),
            Destination("奈良", days: 1, timezone: "Asia/Tokyo"),
            Destination("大阪", days: 3, timezone: "Asia/Tokyo"),
        ]
        return try saveTrip(
            name: "关西春行", start: "2027-04-05", end: "2027-04-11", cities: cities,
            members: ["我", "小林"], currency: "JPY")
    }
    package func reviewCount(_ trip: String) throws -> Int { try pending(trip).count }
    package func batchStatus(_ id: String) throws -> Batch {
        try staging.read { db in
            guard let b = try Batch.fetchOne(db, sql: "SELECT * FROM staging_batches WHERE uuid=?", arguments: [id])
            else { throw TripError("未找到批次") }
            return b
        }
    }

    static let materialTypes = Set(["txt", "url", "webloc", "md", "jpg", "jpeg", "png", "heic", "pdf", "json", "eml"])
    package func inboxFiles() throws -> [URL] {
        return try FileManager.default.contentsOfDirectory(
            at: inbox, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]
        ).filter {
            let v = try $0.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return v.isRegularFile == true && v.isSymbolicLink != true
                && Self.materialTypes.contains($0.pathExtension.lowercased())
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    @discardableResult
    package func importMaterial(_ file: URL) throws -> URL {
        let v = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        try require(v.isRegularFile == true && v.isSymbolicLink != true, "只允许导入普通素材文件")
        let ext = file.pathExtension.lowercased()
        try require(
            Self.materialTypes.contains(ext), "不支持的文件类型"
        )
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let name = formatter.string(from: Date()) + "_" + freshID().prefix(8) + "." + ext
        let dest = inbox.appendingPathComponent(name)
        try FileManager.default.copyItem(at: file, to: dest)
        return dest
    }
    package func markProcessed(_ file: URL) throws {
        // URLs returned by contentsOfDirectory can have a different base URL
        // from the import destination. Compare canonical parents, then move
        // only the regular non-symlink child obtained from our own enumeration.
        let parent = file.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        let root = inbox.standardizedFileURL.resolvingSymlinksInPath()
        guard file.isFileURL, parent.path == root.path,
            let source = try inboxFiles().first(where: { $0.lastPathComponent == file.lastPathComponent })
        else { throw TripError("请先刷新素材列表") }
        let processed = inbox.appendingPathComponent("Processed", isDirectory: true)
        try require(try processed.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true, "归档目录异常")
        try FileManager.default.moveItem(at: source, to: processed.appendingPathComponent(source.lastPathComponent))
    }
}

// In-memory field prototype. It never writes to the Mac's plan or the journal.
package struct FieldDay {
    package enum State: String {
        case done = "已打卡"
        case skipped = "已跳过"
    }
    package struct Expense: Identifiable {
        package let id = UUID()
        package let place: String?
        package let minor: Int
        package let people: Int
        package var shares: [Int] { (0..<people).map { minor / people + ($0 < minor % people ? 1 : 0) } }
    }
    package var order: [String]
    package var states = [String: State]()
    package var comments = [String: String]()
    package var expenses = [Expense]()
    package init(_ order: [String]) { self.order = order }
    package mutating func record(_ raw: String, place: String?, people: Int) throws {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(
            separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts[0].count <= 8,
            parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
            let whole = Int(parts[0]), (1...100).contains(people), parts.count == 1 || parts[1].count <= 2
        else { throw TripError("请输入金额，最多保留两位小数") }
        let cents = parts.count == 1 ? 0 : Int((String(parts[1]) + "0").prefix(2))!
        let minor = whole * 100 + cents
        try require(minor > 0, "金额需大于零")
        expenses.append(Expense(place: place, minor: minor, people: people))
    }
}
