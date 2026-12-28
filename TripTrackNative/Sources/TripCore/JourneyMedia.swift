import CryptoKit
import Foundation
import GRDB
import ImageIO

package struct Photo: Codable, Identifiable, Hashable {
    package let digest: String
    package let size: Int
    package let ext: String
    package var id: String { digest }
    package var key: String { "tt1_photo_" + digest + "." + ext }
    package var valid: Bool {
        digest.utf8.count == 64 && digest.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
            && ["heic", "jpg", "png"].contains(ext) && (1...64 * 1024 * 1024).contains(size)
    }
    package static func inspect(_ url: URL) throws -> Photo {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            let type = CGImageSourceGetType(src) as String?, CGImageSourceGetCount(src) > 0,
            let ext = ["public.jpeg": "jpg", "public.png": "png", "public.heic": "heic", "public.heif": "heic"][type]
        else {
            throw TripError("仅支持 JPEG、HEIC、PNG 照片")
        }
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        var hash = SHA256()
        var count = 0
        while let data = try stream.read(upToCount: 262144), !data.isEmpty {
            try Task.checkCancellation()
            count += data.count
            try require(count <= 64 * 1024 * 1024, "单张照片请控制在 64 MB 内")
            hash.update(data: data)
        }
        return Photo(digest: hash.finalize().map { String(format: "%02x", $0) }.joined(), size: count, ext: ext)
    }
    package func check(_ bytes: Data) throws {
        try require(valid && bytes.count == size && Codec.hash(bytes) == digest, "照片校验失败，原件已保留")
    }
    package func fetch(_ cloud: any ArchiveTransport) async throws -> Data {
        try require(valid, "照片索引损坏")
        let bytes = try await cloud.fetch(key)
        try check(bytes)
        return bytes
    }
    package func send(_ file: URL, to cloud: any ArchiveTransport) async throws {
        try require(try Photo.inspect(file) == self, "文件已变化，请重新选择")
        if let remote = cloud as? NJUCloud {
            try await remote.upload(key, file: file)
        } else {
            try await cloud.put(key, data: Data(contentsOf: file, options: .mappedIfSafe))
        }
        // An upload receipt is not an archive receipt. The Mac verifies the bytes
        // independently before advertising any durable original in its acknowledgement.
    }
    package func thumb(in directory: URL) -> URL {
        directory.appendingPathComponent("Thumbnails", isDirectory: true).appendingPathComponent(digest + ".jpg")
    }
    package func cache(_ file: URL, in directory: URL) throws {
        try require(valid, "照片索引无效")
        let fm = FileManager.default
        let dest = thumb(in: directory)
        let folder = dest.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if fm.fileExists(atPath: dest.path) { return }
        guard
            let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 360,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                ] as CFDictionary)
        else { throw TripError("无法生成缩略图") }
        let tmp = folder.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: tmp) }
        guard let out = CGImageDestinationCreateWithURL(tmp as CFURL, "public.jpeg" as CFString, 1, nil) else {
            throw TripError("缩略图写入失败")
        }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        try require(CGImageDestinationFinalize(out), "缩略图写入失败")
        if !fm.fileExists(atPath: dest.path) { try fm.moveItem(at: tmp, to: dest) }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)).compactMap {
            u -> (URL, Date, Int)? in
            guard u.pathExtension == "jpg", u.deletingPathExtension().lastPathComponent.count == 64,
                let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true
            else { return nil }
            return (u, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
        }.sorted { $0.1 > $1.1 }
        var n = 0
        for f in files {
            n += f.2
            if n > 24 * 1024 * 1024 { try? fm.removeItem(at: f.0) }
        }
    }
}
package struct JournalNote: Codable, Identifiable {
    package let id: String
    package var text: String
    package var rating: Int
    package var photos: [Photo]
    package init(id: String = UUID().uuidString, text: String = "", rating: Int = 0, photos: [Photo] = []) {
        self.id = id
        self.text = text
        self.rating = rating
        self.photos = photos
    }
    func validate() throws {
        try require(
            UUID(uuidString: id) != nil && (0...5).contains(rating) && text.count <= 12000 && photos.count <= 100
                && photos.allSatisfy(\.valid) && Set(photos.map(\.id)).count == photos.count, "记录格式或照片引用有误")
        try require(
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || rating > 0 || !photos.isEmpty,
            "请写一句话、评分或选照片")
    }
}
extension TravelState {
    package var notes: [FieldEvent] {
        activeEvents.filter {
            if case .note = $0.value { return true }
            return false
        }
    }
    package var photos: [Photo] {
        var seen = Set<String>()
        return notes.flatMap { $0.note?.photos ?? [] }.filter { seen.insert($0.id).inserted }
    }
}
extension FieldEvent {
    package var note: JournalNote? {
        if case .note(let note) = value { return note }
        return nil
    }
}
extension Store {
    package func writeNote(_ state: TravelState, note: JournalNote, day: String?, station: String?) throws {
        try note.validate()
        try save(state, key: "note/" + note.id, value: .note(note), day: day, station: station)
    }
    package var cacheRoot: URL {
        if directory != Self.defaultHome { return directory.appendingPathComponent("Cache", isDirectory: true) }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(
            "TripTrack", isDirectory: true)
    }
    private func mediaFile(_ photo: Photo, in folder: String) throws -> URL {
        try require(photo.valid, "无效照片")
        let dir = directory.appendingPathComponent(folder, isDirectory: true)
        let file = dir.appendingPathComponent(photo.key)
        for url in [dir, file] {
            if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
                let expected: FileAttributeType = url == dir ? .typeDirectory : .typeRegular
                try require(attributes[.type] as? FileAttributeType == expected, "原件目录或文件异常，停止读写")
            }
        }
        return file
    }
    package func outbox(_ photo: Photo) throws -> URL { try mediaFile(photo, in: "PendingPhotos") }
    func archiveFile(_ photo: Photo) throws -> URL { try mediaFile(photo, in: "ArchivedPhotos") }
    package func localOriginal(_ photo: Photo) throws -> URL {
        let permanent = try archiveFile(photo)
        if FileManager.default.fileExists(atPath: permanent.path) { return permanent }
        return try outbox(photo)
    }

    // A content-addressed name alone never proves that a previous copy is intact.
    func keep(_ file: URL, photo: Photo, at dest: URL) throws {
        let fm = FileManager.default
        let dir = dest.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if fm.fileExists(atPath: dest.path) {
            try require(try Photo.inspect(dest) == photo, "已有副本校验失败，请保留来源文件")
            return
        }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        try require(info.isRegularFile == true && info.isSymbolicLink != true, "请选择原始照片文件")
        if let available = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        {
            try require(available >= Int64(photo.size), "本机空间不足，未保存原件，请保留原文件并腾出空间后重试")
        }
        let tmp = dir.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: tmp) }
        try fm.copyItem(at: file, to: tmp)
        try require(try Photo.inspect(tmp) == photo, "原件写入校验失败")
        try Task.checkCancellation()
        try fm.moveItem(at: tmp, to: dest)
    }

    package func hold(_ file: URL, photo: Photo) throws {
        try keep(file, photo: photo, at: outbox(photo))
    }

    package func preparePhoto(_ file: URL, excluding existing: [Photo]) async throws -> Photo? {
        let asset = try Photo.inspect(file)
        guard !existing.contains(asset) else { return nil }
        try hold(file, photo: asset)
        try? asset.cache(file, in: cacheRoot)
        return asset
    }

    private func uploadedKey(_ state: TravelState) -> String { "uploadedPhotos/" + state.plan.generation }

    package func retained(_ state: TravelState) -> [Photo] {
        state.photos.filter { p in (try? outbox(p)).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    }
    package func waiting(_ state: TravelState) -> [Photo] {
        let sent = (try? meta(uploadedKey(state), Set<String>.self)) ?? []
        return retained(state).filter { !sent.contains($0.key) }
    }

    // Staging is shared across all trips. Count only, never delete. Include every
    // unresolved head so a conflict cannot make a referenced photo look unused.
    package func unlinkedPhotos() throws -> (count: Int, bytes: Int64) {
        let folder = directory.appendingPathComponent("PendingPhotos", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return (0, 0) }
        try require(
            try fm.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType == .typeDirectory,
            "暂存目录异常")
        let files = try fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("tt1_photo_") }
        guard !files.isEmpty else { return (0, 0) }
        let linked = try main.read { db -> Set<String> in
            let rows = try String.fetchCursor(
                db,
                sql: "SELECT payload FROM change_log WHERE entity LIKE 'journey/%' AND record_id LIKE 'note/%'")
            var removed = Set<String>()
            var links = [String: [String]]()
            let decoder = JSONDecoder()
            while let payload = try rows.next() {
                let event = try decoder.decode(FieldEvent.self, from: Data(payload.utf8))
                removed.formUnion(event.parents)
                if let note = event.note { links[event.id] = note.photos.map(\.key) }
            }
            return Set(links.filter { !removed.contains($0.key) }.values.joined())
        }
        var total: Int64 = 0
        var count = 0
        for name in files where !linked.contains(name) {
            let info = try fm.attributesOfItem(atPath: folder.appendingPathComponent(name).path)
            guard info[.type] as? FileAttributeType == .typeRegular, let size = info[.size] as? NSNumber else {
                throw TripError("暂存文件异常")
            }
            count += 1
            total += size.int64Value
        }
        return (count, total)
    }

    package func flush(
        _ state: TravelState, to cloud: any ArchiveTransport, listed: Set<String>? = nil, only: Set<String>? = nil
    ) async throws {
        let key = uploadedKey(state)
        var sent = try meta(key, Set<String>.self) ?? []
        for asset in state.photos where only?.contains(asset.key) != false {
            try Task.checkCancellation()
            if sent.contains(asset.key), listed?.contains(asset.key) != false { continue }
            var file = try outbox(asset)
            if !FileManager.default.fileExists(atPath: file.path) {
                guard listed?.contains(asset.key) == false else { continue }
                file = try archiveFile(asset)
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
            }
            try await asset.send(file, to: cloud)
            sent.insert(asset.key)
            try saveMeta(key, sent)
        }
    }

    // The publisher creates an independent, verified local copy before sending
    // its media receipt. Interrupted downloads never become archive entries.
    func archiveOriginals(_ state: TravelState, from cloud: any ArchiveTransport) async throws -> Set<String> {
        let fm = FileManager.default
        var verified = Set<String>()
        for asset in state.photos {
            try Task.checkCancellation()
            let dest = try archiveFile(asset)
            let exists = fm.fileExists(atPath: dest.path)
            if !exists || (try? Photo.inspect(dest)) != asset {
                try Task.checkCancellation()
                let tmp: URL
                if let nju = cloud as? NJUCloud {
                    tmp = try await nju.download(asset.key)
                } else {
                    tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try await asset.fetch(cloud).write(to: tmp, options: .withoutOverwriting)
                }
                defer { try? fm.removeItem(at: tmp) }
                if exists {
                    // Verify the replacement on the same volume before displacing
                    // the damaged file. Keep both copies for manual inspection.
                    let fresh = dest.deletingLastPathComponent().appendingPathComponent(freshID())
                    try keep(tmp, photo: asset, at: fresh)
                    defer { try? fm.removeItem(at: fresh) }
                    try Task.checkCancellation()
                    _ = try archiveFile(asset)
                    let backup = asset.key + "." + freshID() + ".damaged"
                    _ = try fm.replaceItemAt(
                        dest, withItemAt: fresh, backupItemName: backup, options: .withoutDeletingBackupItem)
                    try require(try Photo.inspect(dest) == asset, "归档复核失败，未确认归档")
                } else {
                    try keep(tmp, photo: asset, at: dest)
                }
                try? asset.cache(dest, in: cacheRoot)
            }
            verified.insert(asset.key)
        }
        return verified
    }

    func releaseStaged(_ state: TravelState, archived: Set<String>) throws {
        guard !archived.isEmpty, state.conflicts.isEmpty else { return }
        let candidates = retained(state).filter { archived.contains($0.key) }
        guard !candidates.isEmpty else { return }
        var shared = Set<String>()
        // Older builds used one staging directory for every trip.
        for plan in try localPlans() where plan.generation != state.plan.generation {
            shared.formUnion(try self.state(plan).photos.map(\.key))
        }
        for asset in candidates where !shared.contains(asset.key) {
            try Task.checkCancellation()
            let file = try outbox(asset)
            try require(try Photo.inspect(file) == asset, "暂存原件已改变，已保留")
            // A remote acknowledgement retires the upload, never the only
            // local original. Move on the same volume without needing extra space.
            let dest = try archiveFile(asset)
            let fm = FileManager.default
            if fm.fileExists(atPath: dest.path) {
                try require(try Photo.inspect(dest) == asset, "本机副本校验失败，已保留暂存")
                try fm.removeItem(at: file)
            } else {
                try fm.createDirectory(
                    at: dest.deletingLastPathComponent(), withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700])
                try fm.moveItem(at: file, to: dest)
                try require(try Photo.inspect(dest) == asset, "本机原件复核失败")
            }
        }
    }
}
