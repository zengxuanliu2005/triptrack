import Foundation

package enum TravelFile {
    struct Packet: Codable {
        var format: Int
        var body: Data
        var checksum: String
    }
    package static func wrap<T: Encodable>(_ x: T) throws -> Data {
        let data = try Codec.data(x)
        return try Codec.data(Packet(format: 1, body: data, checksum: Codec.hash(data)))
    }
    package static func read<T: Decodable>(_ data: Data, _ type: T.Type) throws -> T {
        try require(data.count <= 64 * 1024 * 1024, "文件过大")
        let file = try JSONDecoder().decode(Packet.self, from: data)
        try require(file.format == 1 && file.checksum == Codec.hash(file.body), "文件版本不支持或校验失败")
        return try JSONDecoder().decode(type, from: file.body)
    }
}
