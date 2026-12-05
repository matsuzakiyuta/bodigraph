import HealthKit
import XCTest
@testable import Bodigraph

final class HealthRecordWriterTests: XCTestCase {
    private let values = RecordEntryValues(
        date: Date(timeIntervalSince1970: 1_700_000_000),
        weightKilograms: Decimal(string: "70.25")!,
        bodyFatPercentage: Decimal(string: "20.50")!
    )

    func testSavesBothSamplesTogetherWithSelectedDateAndConvertedUnits() async throws {
        let capture = SampleCapture()
        let writer = makeWriter { objects in await capture.record(objects) }

        try await writer.save(values)

        let calls = await capture.calls
        XCTAssertEqual(calls.count, 1)
        let samples = try XCTUnwrap(calls.first?.compactMap { $0 as? HKQuantitySample })
        XCTAssertEqual(samples.count, 2)

        let mass = try XCTUnwrap(samples.first { $0.quantityType == HKQuantityType(.bodyMass) })
        let fat = try XCTUnwrap(samples.first { $0.quantityType == HKQuantityType(.bodyFatPercentage) })
        XCTAssertEqual(mass.startDate, values.date)
        XCTAssertEqual(mass.endDate, values.date)
        XCTAssertEqual(fat.startDate, values.date)
        XCTAssertEqual(fat.endDate, values.date)
        XCTAssertEqual(mass.quantity.doubleValue(for: .gramUnit(with: .kilo)), 70.25, accuracy: 0.000001)
        XCTAssertEqual(fat.quantity.doubleValue(for: .percent()), 0.205, accuracy: 0.000001)
    }

    func testUnavailableHealthDataPreventsSave() async {
        let capture = SampleCapture()
        let writer = HealthRecordWriter(
            isHealthDataAvailable: { false },
            authorizationStatus: { _ in .sharingAuthorized },
            saveObjects: { await capture.record($0) }
        )

        do {
            try await writer.save(values)
            XCTFail("Expected unavailable health data")
        } catch {
            XCTAssertEqual(error as? HealthRecordWriteError, .healthDataUnavailable)
        }
        let calls = await capture.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func testMissingOrDeniedWriteAccessPreventsBothSamples() async {
        for status in [HKAuthorizationStatus.notDetermined, .sharingDenied] {
            let capture = SampleCapture()
            let writer = HealthRecordWriter(
                isHealthDataAvailable: { true },
                authorizationStatus: { type in
                    type == HKQuantityType(.bodyFatPercentage) ? status : .sharingAuthorized
                },
                saveObjects: { await capture.record($0) }
            )

            do {
                try await writer.save(values)
                XCTFail("Expected write access error")
            } catch {
                let expected: HealthRecordWriteError = status == .notDetermined
                    ? .authorizationNotDetermined("体脂肪率")
                    : .authorizationDenied("体脂肪率")
                XCTAssertEqual(error as? HealthRecordWriteError, expected)
            }
            let calls = await capture.calls
            XCTAssertTrue(calls.isEmpty)
        }
    }

    func testSaveErrorIsNotReportedAsSuccess() async {
        let expected = NSError(domain: "SaveFailure", code: 42)
        let writer = makeWriter { _ in throw expected }

        do {
            try await writer.save(values)
            XCTFail("Expected save failure")
        } catch {
            XCTAssertEqual((error as NSError).domain, expected.domain)
            XCTAssertEqual((error as NSError).code, expected.code)
        }
    }

    private func makeWriter(
        saveObjects: @escaping ([HKObject]) async throws -> Void
    ) -> HealthRecordWriter {
        HealthRecordWriter(
            isHealthDataAvailable: { true },
            authorizationStatus: { _ in .sharingAuthorized },
            saveObjects: saveObjects
        )
    }
}

@MainActor
final class RecordSaveWorkflowTests: XCTestCase {
    private let values = RecordEntryValues(
        date: Date(timeIntervalSince1970: 1_700_000_000),
        weightKilograms: 70,
        bodyFatPercentage: 20
    )

    func testSaveFailureDoesNotRefresh() async {
        let counter = CallCounter()
        let workflow = RecordSaveWorkflow(
            save: { _ in throw NSError(domain: "SaveFailure", code: 1) },
            refresh: { await counter.increment(); return true }
        )

        do {
            _ = try await workflow.run(values)
            XCTFail("Expected save failure")
        } catch {
            let calls = await counter.calls
            XCTAssertEqual(calls, 0)
        }
    }

    func testRefreshFailureStillReportsSaved() async throws {
        let counter = CallCounter()
        let workflow = RecordSaveWorkflow(
            save: { _ in await counter.increment() },
            refresh: { false }
        )

        let result = try await workflow.run(values)

        XCTAssertEqual(result, .savedRefreshFailed)
        let calls = await counter.calls
        XCTAssertEqual(calls, 1)
    }

    func testSuccessfulSaveAndRefresh() async throws {
        let workflow = RecordSaveWorkflow(save: { _ in }, refresh: { true })
        let result = try await workflow.run(values)
        XCTAssertEqual(result, .savedAndRefreshed)
    }
}

private actor SampleCapture {
    private(set) var calls: [[HKObject]] = []

    func record(_ objects: [HKObject]) {
        calls.append(objects)
    }
}

private actor CallCounter {
    private(set) var calls = 0

    func increment() {
        calls += 1
    }
}
