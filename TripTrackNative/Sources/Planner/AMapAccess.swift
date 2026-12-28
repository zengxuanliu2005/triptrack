import Foundation
import Network
import Security

// Both values live in the password field of a single generic password on this Mac.
// Neither key is supplied as a command line argument or stored in the app bundle.
struct AMapAccess: CustomStringConvertible, CustomDebugStringConvertible {
    enum Failure: Error { case missing, denied, invalid, unavailable }
    static let service = "TripTrack AMap JS"
    static let account = "triptrack"
    let key: String
    private let secret: String
    var description: String { "AMapAccess(<private>)" }
    var debugDescription: String { description }

    init(password: Data) throws {
        guard password.count <= 256, let raw = String(data: password, encoding: .utf8) else { throw Failure.invalid }
        let pair = raw.replacingOccurrences(of: "：", with: ":").split(separator: ":", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard pair.count == 2,
            pair.allSatisfy({ s in
                (16...64).contains(s.utf8.count) && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
            })
        else { throw Failure.invalid }
        key = pair[0]
        secret = pair[1]
    }

    static func read() throws -> AMapAccess {
        var login: SecKeychain?
        guard SecKeychainCopyDomainDefault(.user, &login) == errSecSuccess, let login else { throw Failure.unavailable }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
            kSecMatchSearchList: [login], kSecMatchLimit: kSecMatchLimitOne, kSecReturnData: true,
        ]
        var raw: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &raw) {
        case errSecSuccess:
            guard let data = raw as? Data else { throw Failure.invalid }
            return try AMapAccess(password: data)
        case errSecItemNotFound: throw Failure.missing
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed: throw Failure.denied
        default: throw Failure.unavailable
        }
    }

    // Only the documented AMap JS service endpoints can receive the security code.
    // Never use a page-supplied authority, browser cookies, caller headers or redirects.
    func canReturn(_ data: Data) -> Bool {
        data.count < 16 * 1024 * 1024 && data.range(of: Data(secret.utf8)) == nil
    }
    static let scheme = "triptrack-amap"
    static let localHost = "triptrack-amap://local/_AMapService"
    func upstream(_ request: URLRequest) -> URLRequest? {
        guard let url = request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme == Self.scheme, parts.host == "local", parts.port == nil, parts.user == nil,
            parts.password == nil,
            parts.fragment == nil, request.httpMethod == "GET", url.absoluteString.utf8.count < 16384,
            parts.percentEncodedPath.hasPrefix("/_AMapService/")
        else { return nil }
        let path = String(parts.percentEncodedPath.dropFirst("/_AMapService".count))
        guard path.range(of: "^/(v[0-9]+|maps|rest|service)/[a-zA-Z0-9/_-]+$", options: .regularExpression) != nil,
            !path.contains("//")
        else { return nil }
        let items = parts.queryItems ?? []
        guard !items.contains(where: { $0.name.lowercased() == "jscode" }),
            items.filter({ $0.name.lowercased() == "key" }).allSatisfy({ $0.value == key })
        else { return nil }
        var server = URLComponents()
        server.scheme = "https"
        server.host = path.hasPrefix("/v4/map/styles") ? "webapi.amap.com" : "restapi.amap.com"
        server.path = path
        let query = parts.percentEncodedQuery ?? ""
        server.percentEncodedQuery = (query.isEmpty ? "" : query + "&") + "jscode=" + secret
        guard let target = server.url else { return nil }
        var outgoing = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        outgoing.setValue("application/json, application/javascript, */*", forHTTPHeaderField: "Accept")
        return outgoing
    }
}

private final class AMapRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

// Scope the JS SDK's HTTP serviceHost to this map window. Only the loopback
// interface is bound, at an OS-assigned port and a random per-window prefix.
@MainActor final class AMapRelay {
    private let access: AMapAccess
    private let session: URLSession
    private let listener: NWListener
    private let token = UUID().uuidString
    private var connections = [ObjectIdentifier: NWConnection]()
    private(set) var completed = 0
    private(set) var rejected = 0
    private(set) var failureType = "NONE"
    private var opened: ((URL?) -> Void)?

    init(_ access: AMapAccess) throws {
        self.access = access
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        params.acceptLocalOnly = true
        listener = try NWListener(using: params)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 15
        session = URLSession(configuration: config, delegate: AMapRedirectPolicy(), delegateQueue: nil)
    }
    deinit {
        listener.cancel()
        for c in connections.values { c.cancel() }
        session.invalidateAndCancel()
    }
    private var authority: String? { listener.port.map { "127.0.0.1:\($0.rawValue)" } }
    func start(_ callback: @escaping (URL?) -> Void) {
        opened = callback
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, let opened = self.opened else { return }
                switch state {
                case .ready:
                    self.opened = nil
                    if let a = self.authority {
                        opened(URL(string: "http://" + a + "/" + self.token + "/_AMapService"))
                    } else {
                        opened(nil)
                    }
                case .failed, .cancelled:
                    self.opened = nil
                    opened(nil)
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self, self.connections.count < 24 else {
                    connection.cancel()
                    return
                }
                let id = ObjectIdentifier(connection)
                self.connections[id] = connection
                connection.start(queue: .main)
                self.read(connection, Data())
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self, weak connection] in
                    if let connection { self?.close(connection) }
                }
            }
        }
        listener.start(queue: .main)
    }
    private func close(_ c: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(c))
        c.cancel()
    }
    private func read(_ c: NWConnection, _ data: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] more, _, done, error in
            Task { @MainActor in
                guard let self else {
                    c.cancel()
                    return
                }
                guard let more, error == nil, data.count + more.count <= 24576 else {
                    self.close(c)
                    return
                }
                let buffer = data + more
                guard let delimiter = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                    if done { self.close(c) } else { self.read(c, buffer) }
                    return
                }
                let header = String(decoding: buffer[..<delimiter.lowerBound], as: UTF8.self)
                guard let authority = self.authority,
                    let local = Self.parse(header, authority: authority, token: self.token),
                    let req = self.access.upstream(local)
                else {
                    self.rejected += 1
                    self.failureType = "REQUEST"
                    self.reply(c, status: "403 Forbidden")
                    return
                }
                do {
                    let (data, raw) = try await self.session.data(for: req)
                    guard let response = raw as? HTTPURLResponse, (200...299).contains(response.statusCode),
                        self.access.canReturn(data)
                    else { throw URLError(.badServerResponse) }
                    self.completed += 1
                    let type = response.mimeType ?? "application/json"
                    let mime =
                        [
                            "application/json", "text/javascript", "application/javascript", "text/plain",
                            "application/octet-stream",
                        ].contains(type) ? type : "application/json"
                    self.reply(c, status: "200 OK", type: mime, body: data)
                } catch {
                    self.rejected += 1
                    self.failureType = (error as? URLError)?.code == .badServerResponse ? "RESPONSE" : "NETWORK"
                    self.reply(c, status: "502 Bad Gateway")
                }
            }
        }
    }

    nonisolated static func parse(_ header: String, authority: String, token: String) -> URLRequest? {
        let lines = header.components(separatedBy: "\r\n")
        let words = lines[0].split(separator: " ")
        guard words.count == 3, words[0] == "GET", words[2] == "HTTP/1.1",
            words[1].hasPrefix("/" + token + "/_AMapService/")
        else { return nil }
        var hasHost = false
        for field in lines.dropFirst() {
            guard let i = field.firstIndex(of: ":") else { return nil }
            let value = field[field.index(after: i)...].trimmingCharacters(in: .whitespaces)
            switch field[..<i].lowercased() {
            case "host":
                guard !hasHost, value == authority else { return nil }
                hasHost = true
            case "origin": guard value == "http://" + authority else { return nil }
            case "transfer-encoding": return nil
            case "content-length": guard value == "0" else { return nil }
            default: break
            }
        }
        let path = words[1].dropFirst(token.count + 1)
        guard hasHost, let url = URL(string: "triptrack-amap://local" + String(path)) else { return nil }
        return URLRequest(url: url)
    }
    private func reply(_ c: NWConnection, status: String, type: String = "text/plain", body: Data = Data()) {
        let head =
            "HTTP/1.1 " + status + "\r\nContent-Type: " + type + "\r\nContent-Length: " + String(body.count)
            + "\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        c.send(
            content: Data(head.utf8) + body,
            completion: .contentProcessed { [weak self] _ in
                Task { @MainActor in self?.close(c) }
            })
    }
}
