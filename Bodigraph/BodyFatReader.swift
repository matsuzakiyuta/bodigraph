import Foundation
import HealthKit

struct BodyFatRecord: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let percentage: Double
    let sourceName: String
    let sourceBundleIdentifier: String

    init(id: UUID, date: Date, quantity: HKQuantity, sourceName: String, sourceBundleIdentifier: String) {
        self.id = id
        self.date = date
        self.percentage = quantity.doubleValue(for: .percent()) * 100
        self.sourceName = sourceName
        self.sourceBundleIdentifier = sourceBundleIdentifier
    }

    static func sorted(_ records: [BodyFatRecord]) -> [BodyFatRecord] {
        records.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
}

enum BodyFatReadError: Error, Equatable {
    case healthDataUnavailable
    case missingSource
}

struct BodyFatReader {
    private let isHealthDataAvailable: () -> Bool
    private let fetchSamples: () async throws -> [HKQuantitySample]

    init(healthStore: HKHealthStore = HKHealthStore()) {
        isHealthDataAvailable = { HKHealthStore.isHealthDataAvailable() }
        fetchSamples = {
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(.bodyFatPercentage))],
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

    func load() async throws -> [BodyFatRecord] {
        guard isHealthDataAvailable() else { throw BodyFatReadError.healthDataUnavailable }

        let samples = try await fetchSamples()
        let records = try samples.map { sample in
            guard let sourceRevision = sample.sourceRevision as HKSourceRevision? else {
                throw BodyFatReadError.missingSource
            }
            return BodyFatRecord(
                id: sample.uuid,
                date: sample.startDate,
                quantity: sample.quantity,
                sourceName: sourceRevision.source.name,
                sourceBundleIdentifier: sourceRevision.source.bundleIdentifier
            )
        }
        return BodyFatRecord.sorted(records)
    }
}
