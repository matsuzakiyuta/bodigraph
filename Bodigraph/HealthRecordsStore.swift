import Combine
import Foundation

@MainActor
final class HealthRecordsStore: ObservableObject {
    @Published private(set) var bodyMassRecords: [BodyMassRecord] = []
    @Published private(set) var bodyFatRecords: [BodyFatRecord] = []
    @Published private(set) var hasLoadedBodyMass = false
    @Published private(set) var hasLoadedBodyFat = false
    @Published private(set) var isLoadingBodyMass = false
    @Published private(set) var isLoadingBodyFat = false
    @Published private(set) var bodyMassLoadError: String?
    @Published private(set) var bodyFatLoadError: String?

    private let readBodyMass: () async throws -> [BodyMassRecord]
    private let readBodyFat: () async throws -> [BodyFatRecord]
    private var bodyMassRequestID = 0
    private var bodyFatRequestID = 0

    init(
        readBodyMass: @escaping () async throws -> [BodyMassRecord] = { try await BodyMassReader().load() },
        readBodyFat: @escaping () async throws -> [BodyFatRecord] = { try await BodyFatReader().load() }
    ) {
        self.readBodyMass = readBodyMass
        self.readBodyFat = readBodyFat
    }

    func refreshAll() async {
        async let mass: Void = refreshBodyMass()
        async let fat: Void = refreshBodyFat()
        _ = await (mass, fat)
    }

    func refreshBodyMass() async {
        bodyMassRequestID += 1
        let requestID = bodyMassRequestID
        isLoadingBodyMass = true
        bodyMassLoadError = nil

        do {
            let records = try await readBodyMass()
            guard requestID == bodyMassRequestID else { return }
            bodyMassRecords = BodyMassRecord.sorted(Self.unique(records))
            hasLoadedBodyMass = true
            isLoadingBodyMass = false
        } catch {
            guard requestID == bodyMassRequestID else { return }
            bodyMassLoadError = "体重を読み込めませんでした。もう一度お試しください。\n\(error.localizedDescription)"
            isLoadingBodyMass = false
        }
    }

    func refreshBodyFat() async {
        bodyFatRequestID += 1
        let requestID = bodyFatRequestID
        isLoadingBodyFat = true
        bodyFatLoadError = nil

        do {
            let records = try await readBodyFat()
            guard requestID == bodyFatRequestID else { return }
            bodyFatRecords = BodyFatRecord.sorted(Self.unique(records))
            hasLoadedBodyFat = true
            isLoadingBodyFat = false
        } catch {
            guard requestID == bodyFatRequestID else { return }
            bodyFatLoadError = "体脂肪率を読み込めませんでした。もう一度お試しください。\n\(error.localizedDescription)"
            isLoadingBodyFat = false
        }
    }

    private static func unique<Record: Identifiable>(_ records: [Record]) -> [Record] where Record.ID == UUID {
        var seen = Set<UUID>()
        return records.filter { seen.insert($0.id).inserted }
    }
}
