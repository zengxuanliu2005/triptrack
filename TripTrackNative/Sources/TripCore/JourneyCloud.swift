import CryptoKit
import Foundation

package protocol ArchiveTransport: Sendable {
    func list() async throws -> [String]
    func fetch(_ key: String) async throws -> Data
    func put(_ key: String, data: Data) async throws
}
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

package final class NJUCloud: ArchiveTransport, Sendable {
    private let secret: String
    package static let folder = "/test/"
    package static let library = "triptrack"
    private let session: URLSession
    private static let host = "box.nju.edu.cn"
    package init(token: String) throws {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        try require((8...512).contains(t.utf8.count) && t.utf8.allSatisfy { (33...126).contains($0) }, "请填写专用资料库令牌")
        secret = t
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 35
        c.timeoutIntervalForResource = 240
        session = URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
    }
    deinit { session.finishTasksAndInvalidate() }
    static func valid(_ name: String) -> Bool {
        name.hasPrefix("tt1_") && name.utf8.count <= 245 && !name.contains("..")
            && name.utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
                    || [45, 46, 95].contains($0)
            }
    }
    static func fileURL(_ u: URL) -> Bool {
        u.scheme == "https" && u.host?.lowercased() == host && (u.port == nil || u.port == 443)
            && u.path.hasPrefix("/seafhttp/") && !u.path.contains("..") && u.user == nil && u.password == nil
            && u.fragment == nil
    }
    private func check(_ reply: URLResponse) throws {
        let status = (reply as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return
        case 404: throw TripError("未找到 triptrack/test/ 文件夹或目标文件，已停止传输")
        case 401, 403: throw TripError("NJUBox 拒绝请求，请检查资料库令牌与读写权限（\(status)）")
        default: throw TripError("NJUBox 请求未完成（\(status)），本机记录已保留")
        }
    }
    private func api(_ action: String, _ path: String, overwrite: Bool = false) async throws -> Data {
        var parts = URLComponents(string: "https://box.nju.edu.cn/api/v2.1/via-repo-token/" + action + "/")!
        parts.queryItems = [URLQueryItem(name: "path", value: path)]
        if overwrite { parts.queryItems?.append(URLQueryItem(name: "replace", value: "1")) }
        var r = URLRequest(url: parts.url!)
        r.setValue("Token " + secret, forHTTPHeaderField: "Authorization")
        let (d, h) = try await session.data(for: r)
        try check(h)
        return d
    }
    private func listing() async throws -> (name: String?, files: [String]) {
        let obj = try JSONSerialization.jsonObject(with: await api("dir", Self.folder))
        let root = obj as? [String: Any]
        try require(root?["repo_name"] as? String == Self.library, "资料库名称不符或服务器没有返回库名，请核对 triptrack/test/。未继续传输。")
        guard let items = (root?["dirent_list"] ?? obj) as? [[String: Any]] else { throw TripError("资料库目录格式不受支持") }
        let names = items.compactMap { ($0["name"] ?? $0["obj_name"]) as? String }
        try require(names.count == items.count, "未能解析文件名称")
        return (root?["repo_name"] as? String, names)
    }
    package func list() async throws -> [String] {
        try await listing().files.filter(Self.valid)
    }
    package func confirmTestLibrary() async throws {
        _ = try await listing()
    }
    private func link(_ name: String, upload: Bool) async throws -> URL {
        try require(Self.valid(name), "文件标识无效")
        let d = try await api(
            upload ? "upload-link" : "download-link", upload ? Self.folder : Self.folder + name, overwrite: upload)
        let s = try JSONDecoder().decode(String.self, from: d)
        guard let url = URL(string: s), Self.fileURL(url) else { throw TripError("NJUBox 文件地址不受信任，已停止传输") }
        return url
    }
    // The caller owns this temporary file. Verify media on disk without allocating
    // a second full-resolution Data buffer. Do not follow redirects on signed URLs.
    func download(_ key: String) async throws -> URL {
        let url = try await link(key, upload: false)
        let (file, reply) = try await session.download(from: url)
        do {
            try check(reply)
            try require(
                (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 64 * 1024 * 1024,
                "单文件超过 64 MB")
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }
    package func fetch(_ key: String) async throws -> Data {
        let file = try await download(key)
        defer { try? FileManager.default.removeItem(at: file) }
        return try Data(contentsOf: file, options: .mappedIfSafe)
    }
    package func put(_ key: String, data: Data) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: url, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: url) }
        try await upload(key, file: url)
    }
    package func upload(_ key: String, file: URL) async throws {
        try await confirmTestLibrary()
        var endpoint = try await link(key, upload: true)
        endpoint.append(queryItems: [URLQueryItem(name: "ret-json", value: "1")])
        let boundary = UUID().uuidString
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tt-upload-" + boundary)
        let intro =
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"parent_dir\"\r\n\r\n\(Self.folder)\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"replace\"\r\n\r\n1\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(key)\"\r\nContent-Type: application/octet-stream\r\n\r\n"
        try require(
            FileManager.default.createFile(
                atPath: tmp.path, contents: Data(intro.utf8), attributes: [.posixPermissions: 0o600]), "没有足够的临时空间")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            let source = try FileHandle(forReadingFrom: file)
            defer { try? source.close() }
            let out = try FileHandle(forWritingTo: tmp)
            defer { try? out.close() }
            try out.seekToEnd()
            while let d = try source.read(upToCount: 262144), !d.isEmpty {
                try Task.checkCancellation()
                try out.write(contentsOf: d)
            }
            try out.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
        }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        let (reply, header) = try await session.upload(for: req, fromFile: tmp)
        try check(header)
        let result = try JSONSerialization.jsonObject(with: reply) as? [[String: Any]]
        try require(result?.count == 1 && result?.first?["name"] as? String == key, "网盘文件名不一致，请检查是否存在同名副本")
        if let size = result?.first?["size"] as? Int {
            try require(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == size, "网盘返回的文件大小不符，原件已保留")
        }
    }
}
