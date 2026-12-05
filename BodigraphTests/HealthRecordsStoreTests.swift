import HealthKit
import XCTest
@testable import Bodigraph

@MainActor
final class HealthRecordsStoreTests: XCTestCase {
    func testRefreshesIndependentSeriesAndReplacesDeletedRecords() async {
        let earlier = massRecord(date: 100)
        let later = massRecord(date: 200)
        let fat = fatRecord(date: 150)
        let massReader = ResponseReader([
            .success([later, earlier, later]),
            .success([later])
        ])
        let fatReader = ResponseReader([
            .success([fat, fat]),
            .success([])
        ])
        let store = HealthRecordsStore(
            readBodyMass: { try await massReader.read() },
            readBodyFat: { try await fatReader.read() }
        )

        await store.refreshAll()
        XCTAssertEqual(store.bodyMassRecords.map(\.id), [earlier.id, later.id])
        XCTAssertEqual(store.bodyFatRecords.map(\.id), [fat.id])
        XCTAssertTrue(store.hasLoadedBodyMass)
        XCTAssertTrue(store.hasLoadedBodyFat)

        await store.refreshAll()
        XCTAssertEqual(store.bodyMassRecords.map(\.id), [later.id])
        XCTAssertTrue(store.bodyFatRecords.isEmpty)
    }

    func testOneTypeFailureKeepsPreviousResultWhileOtherUpdates() async {
        let mass = massRecord(date: 100)
        let fat = fatRecord(date: 200)
        let massReader = ResponseReader<BodyMassRecord>([
            .success([mass]),
            .failure(NSError(domain: "test", code: 1))
        ])
        let fatReader = ResponseReader<BodyFatRecord>([
            .success([]),
            .success([fat])
        ])
        let store = HealthRecordsStore(
            readBodyMass: { try await massReader.read() },
            readBodyFat: { try await fatReader.read() }
        )

        await store.refreshAll()
        await store.refreshAll()

        XCTAssertEqual(store.bodyMassRecords.map(\.id), [mass.id])
        XCTAssertNotNil(store.bodyMassLoadError)
        XCTAssertEqual(store.bodyFatRecords.map(\.id), [fat.id])
        XCTAssertNil(store.bodyFatLoadError)
    }

    func testOlderResponseCannotOverwriteNewerResult() async {
        let pending = PendingMassReads()
        let store = HealthRecordsStore(
            readBodyMass: { try await pending.read() },
            readBodyFat: { [] }
        )
        let older = massRecord(date: 100)
        let newer = massRecord(date: 200)

        let first = Task { await store.refreshBodyMass() }
        await pending.waitForCount(1)
        let second = Task { await store.refreshBodyMass() }
        await pending.waitForCount(2)
        await pending.complete(1, with: [newer])
        await second.value
        await pending.complete(0, with: [older])
        await first.value

        XCTAssertEqual(store.bodyMassRecords.map(\.id), [newer.id])
        XCTAssertFalse(store.isLoadingBodyMass)
    }

    private func massRecord(date: TimeInterval) -> BodyMassRecord {
        BodyMassRecord(
            id: UUID(), date: Date(timeIntervalSince1970: date),
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: 70),
            sourceName: "Test", sourceBundleIdentifier: "test"
        )
    }

    private func fatRecord(date: TimeInterval) -> BodyFatRecord {
        BodyFatRecord(
            id: UUID(), date: Date(timeIntervalSince1970: date),
            quantity: HKQuantity(unit: .percent(), doubleValue: 0.2),
            sourceName: "Test", sourceBundleIdentifier: "test"
        )
    }
}

private actor ResponseReader<Record> {
    private var responses: [Result<[Record], Error>]

    init(_ responses: [Result<[Record], Error>]) {
        self.responses = responses
    }

    func read() throws -> [Record] {
        try responses.removeFirst().get()
    }
}

private actor PendingMassReads {
    private var continuations: [CheckedContinuation<[BodyMassRecord], Error>] = []

    func read() async throws -> [BodyMassRecord] {
        try await withCheckedThrowingContinuation { continuations.append($0) }
    }

    func waitForCount(_ count: Int) async {
        while continuations.count < count {
            await Task.yield()
        }
    }

    func complete(_ index: Int, with records: [BodyMassRecord]) {
        continuations[index].resume(returning: records)
    }
}
