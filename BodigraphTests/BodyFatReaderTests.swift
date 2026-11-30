import HealthKit
import XCTest
@testable import Bodigraph

final class BodyFatReaderTests: XCTestCase {
    func testConvertsFractionToPercentageWithoutRounding() {
        let id = UUID()
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let record = BodyFatRecord(
            id: id,
            date: date,
            quantity: HKQuantity(unit: .percent(), doubleValue: 0.235),
            sourceName: "Other App",
            sourceBundleIdentifier: "example.other-app"
        )

        XCTAssertEqual(record.id, id)
        XCTAssertEqual(record.date, date)
        XCTAssertEqual(record.percentage, 23.5, accuracy: 0.0000001)
        XCTAssertEqual(record.sourceName, "Other App")
        XCTAssertEqual(record.sourceBundleIdentifier, "example.other-app")
    }

    func testConvertsZeroAndFullScale() {
        XCTAssertEqual(makeRecord(id: UUID(), date: Date(), fraction: 0).percentage, 0)
        XCTAssertEqual(makeRecord(id: UUID(), date: Date(), fraction: 1).percentage, 100)
    }

    func testSortsByDateAndKeepsRecordsAtTheSameTime() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let earlier = makeRecord(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, date: date.addingTimeInterval(-1), fraction: 0.2)
        let firstAtDate = makeRecord(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, date: date, fraction: 0.21)
        let secondAtDate = makeRecord(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, date: date, fraction: 0.22)

        let sorted = BodyFatRecord.sorted([secondAtDate, firstAtDate, earlier])
        XCTAssertEqual(sorted.map(\.id), [earlier.id, firstAtDate.id, secondAtDate.id])
    }

    func testNoSamplesReturnsEmptyArray() async throws {
        let reader = BodyFatReader(isHealthDataAvailable: { true }, fetchSamples: { [] })
        let records = try await reader.load()
        XCTAssertTrue(records.isEmpty)
    }

    func testUnavailableHealthDataThrows() async {
        let reader = BodyFatReader(isHealthDataAvailable: { false }, fetchSamples: { [] })
        do {
            _ = try await reader.load()
            XCTFail("Expected healthDataUnavailable")
        } catch {
            XCTAssertEqual(error as? BodyFatReadError, .healthDataUnavailable)
        }
    }

    func testQueryErrorIsNotTreatedAsEmptyData() async {
        let expected = NSError(domain: "BodyFatReaderTests", code: 42)
        let reader = BodyFatReader(isHealthDataAvailable: { true }, fetchSamples: { throw expected })
        do {
            _ = try await reader.load()
            XCTFail("Expected query error")
        } catch {
            XCTAssertEqual((error as NSError).domain, expected.domain)
            XCTAssertEqual((error as NSError).code, expected.code)
        }
    }

    func testSampleWithoutSourceFailsConversion() async {
        let sample = HKQuantitySample(
            type: HKQuantityType(.bodyFatPercentage),
            quantity: HKQuantity(unit: .percent(), doubleValue: 0.2),
            start: Date(),
            end: Date()
        )
        let reader = BodyFatReader(isHealthDataAvailable: { true }, fetchSamples: { [sample] })
        do {
            _ = try await reader.load()
            XCTFail("Expected missingSource")
        } catch {
            XCTAssertEqual(error as? BodyFatReadError, .missingSource)
        }
    }

    private func makeRecord(id: UUID, date: Date, fraction: Double) -> BodyFatRecord {
        BodyFatRecord(
            id: id,
            date: date,
            quantity: HKQuantity(unit: .percent(), doubleValue: fraction),
            sourceName: "Bodigraph",
            sourceBundleIdentifier: "app.weightlog.bodigraph"
        )
    }
}
