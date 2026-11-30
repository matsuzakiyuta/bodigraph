import Foundation
import HealthKit

struct BodyMassRecord: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let kilograms: Double
    let sourceName: String
    let sourceBundleIdentifier: String

    init(id: UUID, date: Date, quantity: HKQuantity, sourceName: String, sourceBundleIdentifier: String) {
        self.id = id
        self.date = date
        self.kilograms = quantity.doubleValue(for: .gramUnit(with: .kilo))
        self.sourceName = sourceName
        self.sourceBundleIdentifier = sourceBundleIdentifier
    }

    static func sorted(_ records: [BodyMassRecord]) -> [BodyMassRecord] {
        records.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
}

enum BodyMassReadError: Error, Equatable {
    case healthDataUnavailable
    case missingSource
}

struct BodyMassReader {
    private let isHealthDataAvailable: () -> Bool
    private let fetchSamples: () async throws -> [HKQuantitySample]

    init(healthStore: HKHealthStore = HKHealthStore()) {
        isHealthDataAvailable = { HKHealthStore.isHealthDataAvailable() }
        fetchSamples = {
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
                sortDescriptors: [],
                limit: nil
            )
            return try await descriptor.result(for: healthStore)
        }
    }

    init(
        isHealthDataAvailable: @escaping () -> Bool,
        fetchSamples: @escaping () async throws -> [HKQuantitySample]
    ) {
        self.isHealthDataAvailable = isHealthDataAvailable
        self.fetchSamples = fetchSamples
    }

    func load() async throws -> [BodyMassRecord] {
        guard isHealthDataAvailable() else { throw BodyMassReadError.healthDataUnavailable }

        let samples = try await fetchSamples()
        let records = try samples.map { sample in
            guard let sourceRevision = sample.sourceRevision as HKSourceRevision? else {
                throw BodyMassReadError.missingSource
            }
            return BodyMassRecord(
                id: sample.uuid,
                date: sample.startDate,
                quantity: sample.quantity,
                sourceName: sourceRevision.source.name,
                sourceBundleIdentifier: sourceRevision.source.bundleIdentifier
            )
        }
        return BodyMassRecord.sorted(records)
    }
}
