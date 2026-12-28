import XCTest

@testable import TripCore

final class ShortcutContractTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TripTrackLab/Shortcuts")
    }

    func testEmergencySchemaMatchesMoneyAndBill() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("expense.schema.json"))
        let schema = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let fields = try XCTUnwrap(schema["properties"] as? [String: [String: Any]])
        XCTAssertEqual(fields["currency"]?["enum"] as? [String], Money.supported)
        XCTAssertEqual(fields["category"]?["enum"] as? [String], Bill.categories)
        XCTAssertEqual(fields["amountMinor"]?["maximum"] as? Int, 999_999_999_999)
    }

    func testEmergencyExamplesUseExactMinorUnitsWithoutTrip() throws {
        struct Draft: Decodable {
            let recordId, occurredAt, utcOffset, category, currency, amountText: String
            let amountMinor: Int
            let tripId: String?
        }
        let folder = root.appendingPathComponent("examples/EmergencyExpenses")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        var ids = Set<UUID>()
        var precisions = Set<Int>()
        for file in files {
            let row = try JSONDecoder().decode(Draft.self, from: Data(contentsOf: file))
            XCTAssertNil(row.tripId)
            let id = try XCTUnwrap(UUID(uuidString: row.recordId))
            XCTAssertTrue(ids.insert(id).inserted)
            XCTAssertEqual(file.lastPathComponent, row.recordId + ".json")
            XCTAssertTrue(row.occurredAt.hasSuffix(row.utcOffset))
            XCTAssertNotNil(ISO8601DateFormatter().date(from: row.occurredAt))
            XCTAssertTrue(Bill.categories.contains(row.category))
            XCTAssertEqual(try Money.parse(row.amountText, row.currency), row.amountMinor)
            precisions.insert(Money.precision(row.currency))
        }
        XCTAssertEqual(precisions, [0, 2, 3])
        XCTAssertEqual(ids.count, 4)
    }
}
