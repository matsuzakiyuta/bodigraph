import Foundation
import HealthKit

enum HealthRecordWriteError: LocalizedError, Equatable {
    case healthDataUnavailable
    case authorizationNotDetermined(String)
    case authorizationDenied(String)

    var errorDescription: String? {
        switch self {
        case .healthDataUnavailable:
            "この端末ではヘルスケアを利用できません。"
        case .authorizationNotDetermined(let name):
            "\(name)の書き込み権限が未選択です。ホームの「ヘルスケアと連携」から権限を設定してください。"
        case .authorizationDenied(let name):
            "\(name)の書き込みが許可されていません。ヘルスケアアプリまたは設定で権限を確認してください。"
        }
    }
}

struct HealthRecordWriter {
    private let isHealthDataAvailable: () -> Bool
    private let authorizationStatus: (HKObjectType) -> HKAuthorizationStatus
    private let saveObjects: ([HKObject]) async throws -> Void

    init(healthStore: HKHealthStore = HKHealthStore()) {
        isHealthDataAvailable = { HKHealthStore.isHealthDataAvailable() }
        authorizationStatus = { healthStore.authorizationStatus(for: $0) }
        saveObjects = { try await healthStore.save($0) }
    }

    init(
        isHealthDataAvailable: @escaping () -> Bool,
        authorizationStatus: @escaping (HKObjectType) -> HKAuthorizationStatus,
        saveObjects: @escaping ([HKObject]) async throws -> Void
    ) {
        self.isHealthDataAvailable = isHealthDataAvailable
        self.authorizationStatus = authorizationStatus
        self.saveObjects = saveObjects
    }

    func save(_ values: RecordEntryValues) async throws {
        guard isHealthDataAvailable() else { throw HealthRecordWriteError.healthDataUnavailable }

        let bodyMassType = HKQuantityType(.bodyMass)
        let bodyFatType = HKQuantityType(.bodyFatPercentage)
        try checkWriteAccess(for: bodyMassType, name: "体重")
        try checkWriteAccess(for: bodyFatType, name: "体脂肪率")

        let bodyMass = HKQuantitySample(
            type: bodyMassType,
            quantity: HKQuantity(
                unit: .gramUnit(with: .kilo),
                doubleValue: NSDecimalNumber(decimal: values.weightKilograms).doubleValue
            ),
            start: values.date,
            end: values.date
        )
        let bodyFat = HKQuantitySample(
            type: bodyFatType,
            quantity: HKQuantity(
                unit: .percent(),
                doubleValue: NSDecimalNumber(decimal: values.bodyFatPercentage / 100).doubleValue
            ),
            start: values.date,
            end: values.date
        )

        let samples: [HKObject] = [bodyMass, bodyFat]
        try await saveObjects(samples)
    }

    private func checkWriteAccess(for type: HKObjectType, name: String) throws {
        switch authorizationStatus(type) {
        case .sharingAuthorized:
            return
        case .notDetermined:
            throw HealthRecordWriteError.authorizationNotDetermined(name)
        case .sharingDenied:
            throw HealthRecordWriteError.authorizationDenied(name)
        @unknown default:
            throw HealthRecordWriteError.authorizationDenied(name)
        }
    }
}

enum RecordSaveResult: Equatable {
    case savedAndRefreshed
    case savedRefreshFailed
}

@MainActor
struct RecordSaveWorkflow {
    let save: (RecordEntryValues) async throws -> Void
    let refresh: () async -> Bool

    func run(_ values: RecordEntryValues) async throws -> RecordSaveResult {
        try await save(values)
        return await refresh() ? .savedAndRefreshed : .savedRefreshFailed
    }
}
