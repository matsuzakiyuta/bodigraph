import HealthKit
import XCTest
@testable import Bodigraph

final class BodyMassReaderTests: XCTestCase {
    func testConvertsPoundsToKilogramsWithoutRounding() {
        let id = UUID()
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let record = BodyMassRecord(
            id: id,
            date: date,
            quantity: HKQuantity(unit: .pound(), doubleValue: 150),
            sourceName: "Other App",
            sourceBundleIdentifier: "example.other-app"
        )

        XCTAssertEqual(record.id, id)
        XCTAssertEqual(record.date, date)
        XCTAssertEqual(record.kilograms, 68.0388555, accuracy: 0.0000001)
        XCTAssertEqual(record.sourceName, "Other App")
        XCTAssertEqual(record.sourceBundleIdentifier, "example.other-app")
    }

    func testSortsByDateAndKeepsRecordsAtTheSameTime() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let earlier = makeRecord(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, date: date.addingTimeInterval(-1))
        let firstAtDate = makeRecord(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, date: date)
        let secondAtDate = makeRecord(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, date: date)

        let sorted = BodyMassRecord.sorted([secondAtDate, firstAtDate, earlier])
        XCTAssertEqual(sorted.map(\.id), [earlier.id, firstAtDate.id, secondAtDate.id])
    }

    func testNoSamplesReturnsEmptyArray() async throws {
        let reader = BodyMassReader(isHealthDataAvailable: { true }, fetchSamples: { [] })
        let records = try await reader.load()
        XCTAssertTrue(records.isEmpty)
    }

    func testUnavailableHealthDataThrows() async {
        let reader = BodyMassReader(isHealthDataAvailable: { false }, fetchSamples: { [] })
        do {
            _ = try await reader.load()
            XCTFail("Expected healthDataUnavailable")
        } catch {
            XCTAssertEqual(error as? BodyMassReadError, .healthDataUnavailable)
        }
    }

    func testQueryErrorIsNotTreatedAsEmptyData() async {
        let expected = NSError(domain: "BodyMassReaderTests", code: 42)
        let reader = BodyMassReader(isHealthDataAvailable: { true }, fetchSamples: { throw expected })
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
            type: HKQuantityType(.bodyMass),
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: 70),
            start: Date(),
            end: Date()
        )
        let reader = BodyMassReader(isHealthDataAvailable: { true }, fetchSamples: { [sample] })
        do {
            _ = try await reader.load()
            XCTFail("Expected missingSource")
        } catch {
            XCTAssertEqual(error as? BodyMassReadError, .missingSource)
        }
    }

    private func makeRecord(id: UUID, date: Date) -> BodyMassRecord {
        BodyMassRecord(
            id: id,
            date: date,
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: 70),
            sourceName: "Bodigraph",
            sourceBundleIdentifier: "app.weightlog.bodigraph"
        )
    }
}
