import Foundation

/// Single-trip, flat directory. Only generated names are used for package paths.
/// Checksums detect damage, not provenance. No credentials, caches or other trips.
package struct TravelPackage {
    package let url: URL
    package let name: String
    package let photoCount: Int
    package let attachmentCount: Int
    package let pendingCount: Int
    package let problems: [String]
    package var legacy: Bool { manifest == nil }
    fileprivate let fingerprint: String
    fileprivate let manifest: Manifest?
    fileprivate let structure: Data

    fileprivate struct Document: Codable {
        let booking: String
        let ext: String
        let bytes: Int
        let digest: String
        func filename(_ index: Int) -> String { "document-\(index + 1).\(ext)" }
    }

    fileprivate struct Manifest: Codable {
        let format: Int
        let trip: String
        let structureSHA256: String
        let photos: [Photo]
        let pending: Set<String>
        let documents: [Document]
    }

    fileprivate static let limit = 64 * 1024 * 1024

    fileprivate static func check(_ url: URL, folder: Bool = false) throws {
        let info = try FileManager.default.attributesOfItem(atPath: url.path)
        let type: FileAttributeType = folder ? .typeDirectory : .typeRegular
        try require(info[.type] as? FileAttributeType == type, "旅行包不能包含链接或特殊文件")
    }

    fileprivate static func read(_ url: URL, maxBytes: Int = limit) throws -> Data {
        try check(url)
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: maxBytes + 1) ?? Data()
        try require(!data.isEmpty && data.count <= maxBytes, "文件为空或超过大小限制")
        return data
    }

    package static func inspect(_ url: URL) throws -> Self {
        let packet: Data
        let index: Manifest?
        let fingerprint: String
        if url.pathExtension.lowercased() == "json" {
            packet = try read(url)
            index = nil
            fingerprint = Codec.hash(packet)
        } else {
            try check(url, folder: true)
            let raw = try read(url.appendingPathComponent("manifest.json"), maxBytes: 8 * 1024 * 1024)
            fingerprint = Codec.hash(raw)
            let digest = try read(url.appendingPathComponent("manifest.sha256"), maxBytes: 128)
            try require(digest == Data(fingerprint.utf8), "旅行包清单校验失败")
            let list = try JSONDecoder().decode(Manifest.self, from: raw)
            try require(list.format == 1, "不支持的旅行包版本")
            packet = try read(url.appendingPathComponent("structure.json"))
            try require(Codec.hash(packet) == list.structureSHA256, "计划与记录校验失败")
            index = list
        }
        let backup = try TravelFile.read(packet, JourneyBackup.self)
        let plan = backup.plan
        try plan.validate()
        try Store.validateStream(backup.changes, plan: plan)
        let state = TravelState(plan: plan, events: backup.changes)
        let photos = state.photos
        var problems = [String]()
        if let list = index {
            let bookings = Set((plan.reservations ?? []).map(\.id))
            try require(
                list.trip == plan.id && Set(list.photos) == Set(photos) && list.photos.count == photos.count
                    && list.pending.isSubset(of: Set(photos.map(\.key))), "旅行包与原件清单不一致")
            for (i, photo) in list.photos.enumerated() {
                try Task.checkCancellation()
                try require(photo.valid, "照片索引无效")
                let file = url.appendingPathComponent(photo.key)
                do {
                    try check(file)
                    try require(try Photo.inspect(file) == photo, "照片校验失败")
                } catch {
                    try Task.checkCancellation()
                    problems.append(issue(file, label: "照片 \(i + 1)"))
                }
            }
            for (i, doc) in list.documents.enumerated() {
                try Task.checkCancellation()
                try require(
                    bookings.contains(doc.booking) && Store.materialTypes.contains(doc.ext)
                        && (1...limit).contains(doc.bytes), "订单附件索引无效")
                let file = url.appendingPathComponent(doc.filename(i))
                do {
                    let data = try read(file, maxBytes: doc.bytes)
                    try require(data.count == doc.bytes && Codec.hash(data) == doc.digest, "附件校验失败")
                } catch {
                    problems.append(issue(file, label: "订单附件 \(i + 1)"))
                }
            }
        }
        return Self(
            url: url, name: plan.trip.name, photoCount: photos.count,
            attachmentCount: index?.documents.count ?? 0, pendingCount: index?.pending.count ?? 0,
            problems: problems, fingerprint: fingerprint, manifest: index, structure: packet)
    }

    private static func issue(_ path: URL, label: String) -> String {
        label + (FileManager.default.fileExists(atPath: path.path) ? " 损坏或不可读" : " 缺失")
    }
}

extension Store {
    package func exportPackage(_ selected: PublishedPlan, into parent: URL) throws -> URL {
        try require(!agent && selected.writer == deviceID, "请在发布这趟旅行的 Mac 导出")
        let fm = FileManager.default
        try TravelPackage.check(parent, folder: true)
        let current = try state(plan(selected.id))
        try require(current.conflicts.isEmpty, "请先处理旅行冲突")
        let id = freshID()
        let temp = parent.appendingPathComponent(".triptrack-\(id)", isDirectory: true)
        let dest = parent.appendingPathComponent("TripTrack-\(id).triptrackpkg", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: temp) }
        let packet = try TravelFile.wrap(JourneyBackup(current))
        try packet.write(to: temp.appendingPathComponent("structure.json"), options: .withoutOverwriting)
        let photos = current.photos.sorted { $0.key < $1.key }
        var pending = Set<String>()
        for photo in photos {
            try Task.checkCancellation()
            let staged = try outbox(photo)
            let source: URL
            if fm.fileExists(atPath: staged.path) {
                source = staged
                pending.insert(photo.key)
            } else {
                source = try archiveFile(photo)
            }
            try require(fm.fileExists(atPath: source.path), "缺少照片原件，未生成旅行包")
            try fm.copyItem(at: source, to: temp.appendingPathComponent(photo.key))
        }
        var documents = [TravelPackage.Document]()
        for order in current.plan.reservations ?? [] {
            let names = try meta("files/" + order.id, [String].self) ?? []
            for name in names {
                try Task.checkCancellation()
                try TravelPackage.check(inbox, folder: true)
                let file = inbox.appendingPathComponent(name)
                let ext = file.pathExtension.lowercased()
                try require(
                    name == file.lastPathComponent && !name.contains("/") && Store.materialTypes.contains(ext),
                    "订单附件名称无效")
                let data = try TravelPackage.read(file)
                let item = TravelPackage.Document(
                    booking: order.id, ext: ext, bytes: data.count, digest: Codec.hash(data))
                try data.write(
                    to: temp.appendingPathComponent(item.filename(documents.count)), options: .withoutOverwriting)
                documents.append(item)
            }
        }
        let index = TravelPackage.Manifest(
            format: 1, trip: selected.id, structureSHA256: Codec.hash(packet),
            photos: photos, pending: pending, documents: documents)
        let data = try Codec.data(index)
        try data.write(to: temp.appendingPathComponent("manifest.json"), options: .withoutOverwriting)
        try Data(Codec.hash(data).utf8).write(
            to: temp.appendingPathComponent("manifest.sha256"), options: .withoutOverwriting)
        let result = try TravelPackage.inspect(temp)
        try require(result.problems.isEmpty, "原件或附件校验失败，未生成旅行包")
        try require(
            try plan(selected.id).revision == current.plan.revision && state(current.plan).clock == current.clock,
            "旅行在导出时发生变化，请重新导出")
        try fm.moveItem(at: temp, to: dest)
        return dest
    }

    package func restorePackage(_ preview: TravelPackage) throws -> String {
        try require(!agent && preview.problems.isEmpty, "请先补齐旅行包")
        let checked = try TravelPackage.inspect(preview.url)
        try require(
            checked.problems.isEmpty && preview.fingerprint == checked.fingerprint
                && preview.legacy == checked.legacy, "预览后文件已变化，请重新检查")
        guard let list = checked.manifest else { return try recover(checked.structure) }
        var files = [String: [String]]()
        var imported = [URL]()
        var committed = false
        defer {
            if !committed {
                for file in imported { try? FileManager.default.removeItem(at: file) }
            }
        }
        try TravelPackage.check(inbox, folder: true)
        for (i, doc) in list.documents.enumerated() {
            let file = try importMaterial(checked.url.appendingPathComponent(doc.filename(i)))
            imported.append(file)
            try require(try Codec.hash(TravelPackage.read(file)) == doc.digest, "附件写入校验失败")
            files[doc.booking, default: []].append(file.lastPathComponent)
        }
        for photo in list.photos {
            let file = checked.url.appendingPathComponent(photo.key)
            let dest = try list.pending.contains(photo.key) ? outbox(photo) : archiveFile(photo)
            try keep(file, photo: photo, at: dest)
            try require(try Photo.inspect(dest) == photo, "恢复的照片校验失败")
        }
        let id = try recover(checked.structure, attachments: files)
        committed = true
        let recovered = try state(plan(id))
        try require(Set(recovered.photos) == Set(list.photos), "副本已创建，照片引用需核对")
        let recoveredNames = try (recovered.plan.reservations ?? []).flatMap {
            try meta("files/" + $0.id, [String].self) ?? []
        }
        try require(recoveredNames.sorted() == imported.map(\.lastPathComponent).sorted(), "副本已创建，附件关联需核对")
        return id
    }
}
