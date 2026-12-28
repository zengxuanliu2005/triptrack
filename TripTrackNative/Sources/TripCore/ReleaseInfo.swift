import CryptoKit
import Foundation

/// Only a signed manifest may supply a version number. Downloads and installation
/// stay on the Mac. A release server cannot choose where to send the user.
package struct ReleaseInfo: Decodable {
    private let product: String
    private let format: Int
    private let tag: String
    private let assets: [String: Asset]
    package let version: String
    package let build: Int

    private struct Asset: Decodable {
        let name: String
        let size: Int
        let sha256: String
    }

    private static let repository = "https://github.com/zengxuanliu2005/triptrack/releases/"
    package var page: URL { URL(string: Self.repository + "tag/" + tag)! }

    package static func verified(_ body: Data, signature: Data, publicKey: Data) throws -> Self {
        let verifier = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        try require(body.count <= 65536 && verifier.isValidSignature(signature, for: body), "更新清单签名无效")
        let candidate = try JSONDecoder().decode(Self.self, from: body)
        let parts = candidate.version.split(separator: ".", omittingEmptySubsequences: false)
        guard candidate.product == "TripTrack", candidate.format == 1,
            parts.count == 3, parts.allSatisfy({ UInt32($0).map { String($0) } == String($0) && $0.count <= 6 }),
            (16...2_147_483_647).contains(candidate.build),
            candidate.tag == "v\(candidate.version)-build.\(candidate.build)",
            let asset = candidate.assets["ios"],
            asset.name == "TripTrack-iPhone-\(candidate.version)-\(candidate.build).ipa",
            asset.size > 0, asset.sha256.utf8.count == 64,
            asset.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw TripError("更新清单与 iPhone 安装包不匹配") }
        return candidate
    }

    package static func latest(publicKey: String) async throws -> Self {
        guard let key = Data(base64Encoded: publicKey), key.count == 32 else { throw TripError("缺少更新公钥") }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        func fetch(_ ext: String, limit: Int) async throws -> Data {
            let url = URL(string: Self.repository + "latest/download/TripTrack-update." + ext)!
            let (stream, response) = try await session.bytes(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url?.scheme == "https",
                let host = http.url?.host,
                ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(host)
            else { throw TripError("无法读取 GitHub 发布信息") }
            var data = Data()
            for try await byte in stream {
                try require(data.count < limit, "更新清单超过大小限制")
                data.append(byte)
            }
            return data
        }
        let body = try await fetch("json", limit: 65536)
        let raw = try await fetch("sig", limit: 256)
        guard
            let signature = Data(
                base64Encoded: String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        else { throw TripError("无法读取更新签名") }
        return try verified(body, signature: signature, publicKey: key)
    }
}
