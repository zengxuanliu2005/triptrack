import CryptoKit
import XCTest

@testable import TripCore

final class ReleaseInfoTests: XCTestCase {
    func testManifestBindsOnlyExpectedIPhoneRelease() throws {
        let key = Curve25519.Signing.PrivateKey()
        func parse(_ file: String, tag: String = "v0.8.2-build.16", alter: Bool = false) throws -> ReleaseInfo {
            let data = try JSONSerialization.data(withJSONObject: [
                "format": 1, "version": "0.8.2", "product": "TripTrack", "build": 16, "tag": tag,
                "assets": ["ios": ["name": file, "size": 3456, "sha256": String(repeating: "a", count: 64)]],
            ])
            let sig = try key.signature(for: data)
            return try ReleaseInfo.verified(
                alter ? data + Data(" ".utf8) : data,
                signature: sig, publicKey: key.publicKey.rawRepresentation)
        }
        let file = "TripTrack-iPhone-0.8.2-16.ipa"
        let good = try parse(file)
        XCTAssertEqual(good.build, 16)
        XCTAssertEqual(
            good.page.absoluteString, "https://github.com/zengxuanliu2005/triptrack/releases/tag/v0.8.2-build.16")
        XCTAssertThrowsError(try parse(file, alter: true))
        XCTAssertThrowsError(try parse("TripTrack-iPhone-0.8.2-17.ipa"))
        XCTAssertThrowsError(try parse(file, tag: "wrong"))
    }
}
