import HealthKit
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @State private var showingRecordEntry = false
    @State private var showingGoalSettings = false
    @State private var isHealthDataAvailable = false
    @State private var isRequestingHealthAccess = false
    @State private var hasRequestedReadAccess = false
    @State private var healthRequestError: String?
    @State private var bodyMassWriteStatus: HKAuthorizationStatus = .notDetermined
    @State private var bodyFatWriteStatus: HKAuthorizationStatus = .notDetermined
    @State private var bodyMassRecords: [BodyMassRecord] = []
    @State private var hasLoadedBodyMass = false
    @State private var isLoadingBodyMass = false
    @State private var bodyMassLoadError: String?
    @State private var bodyFatRecords: [BodyFatRecord] = []
    @State private var hasLoadedBodyFat = false
    @State private var isLoadingBodyFat = false
    @State private var bodyFatLoadError: String?

    private let healthStore = HKHealthStore()
    private let bodyMassReader = BodyMassReader()
    private let bodyFatReader = BodyFatReader()
    private let bodyMassType = HKQuantityType(.bodyMass)
    private let bodyFatType = HKQuantityType(.bodyFatPercentage)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        Button("記録する", systemImage: "plus") {
                            showingRecordEntry = true
                        }
                        .buttonStyle(.borderedProminent)

                        Button("目標体重を設定", systemImage: "target") {
                            showingGoalSettings = true
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)

                    healthAccessSection
                    bodyMassSection
                    bodyFatSection

                    if bodyMassRecords.isEmpty && bodyFatRecords.isEmpty {
                        ContentUnavailableView(
                            "まだ記録がありません",
                            systemImage: "chart.xyaxis.line",
                            description: Text("体重と体脂肪率を記録すると、ここで変化を確認できます")
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Bodigraph")
            .sheet(isPresented: $showingRecordEntry) {
                RecordEntryView()
            }
            .sheet(isPresented: $showingGoalSettings) {
                GoalSettingsView()
            }
            .onAppear(perform: refreshHealthAccessStatus)
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    refreshHealthAccessStatus()
                    if hasLoadedBodyMass && !isRequestingHealthAccess {
                        Task { await loadBodyMass() }
                    }
                    if hasLoadedBodyFat && !isRequestingHealthAccess {
                        Task { await loadBodyFat() }
                    }
                }
            }
        }
    }

    private var healthAccessSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ヘルスケア")
                .font(.headline)

            Button("ヘルスケアと連携", systemImage: "heart.text.square") {
                Task { await requestHealthAccess() }
            }
            .buttonStyle(.bordered)
            .disabled(!isHealthDataAvailable || isRequestingHealthAccess)

            if !isHealthDataAvailable {
                Text("この端末ではヘルスケアを利用できません。")
            } else {
                if isRequestingHealthAccess {
                    ProgressView("権限を確認しています")
                }

                LabeledContent("体重の書き込み", value: writeStatusText(bodyMassWriteStatus))
                LabeledContent("体脂肪率の書き込み", value: writeStatusText(bodyFatWriteStatus))

                if bodyMassWriteStatus == .sharingDenied || bodyFatWriteStatus == .sharingDenied {
                    Text("書き込み権限はヘルスケアアプリまたは設定で確認・変更できます。")
                }

                Text(hasRequestedReadAccess
                     ? "体重・体脂肪率の読み取り許可を要求済みです。許可内容はヘルスケアで確認してください。"
                     : "体重・体脂肪率の読み取り許可は連携ボタンから要求できます。現在の許可内容はヘルスケアで確認してください。")
            }

            if let healthRequestError {
                Text(healthRequestError)
                    .foregroundStyle(.red)

                if isHealthDataAvailable {
                    Button("再試行") {
                        Task { await requestHealthAccess() }
                    }
                    .disabled(isRequestingHealthAccess)
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var bodyMassSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("体重記録")
                .font(.headline)

            Button("体重を読み込む", systemImage: "arrow.clockwise") {
                Task { await loadBodyMass() }
            }
            .buttonStyle(.bordered)
            .disabled(!isHealthDataAvailable || isLoadingBodyMass || isRequestingHealthAccess)

            if isLoadingBodyMass {
                ProgressView("体重を読み込んでいます")
            } else if let bodyMassLoadError {
                Text(bodyMassLoadError)
                    .foregroundStyle(.red)
            } else if hasLoadedBodyMass {
                Text("読み込んだ体重記録: \(bodyMassRecords.count)件")

                if let latest = bodyMassRecords.last {
                    Text("最新: \(latest.kilograms.formatted(.number.precision(.fractionLength(0...2)))) kg · \(latest.date.formatted(date: .abbreviated, time: .shortened))")
                    Text("記録元: \(latest.sourceName)")
                } else {
                    Text("読み込める体重記録がありません。読み取り権限はヘルスケアで確認できます。")
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var bodyFatSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("体脂肪率記録")
                .font(.headline)

            Button("体脂肪率を読み込む", systemImage: "arrow.clockwise") {
                Task { await loadBodyFat() }
            }
            .buttonStyle(.bordered)
            .disabled(!isHealthDataAvailable || isLoadingBodyFat || isRequestingHealthAccess)

            if isLoadingBodyFat {
                ProgressView("体脂肪率を読み込んでいます")
            } else if let bodyFatLoadError {
                Text(bodyFatLoadError)
                    .foregroundStyle(.red)
            } else if hasLoadedBodyFat {
                Text("読み込んだ体脂肪率記録: \(bodyFatRecords.count)件")

                if let latest = bodyFatRecords.last {
                    Text("最新: \(latest.percentage.formatted(.number.precision(.fractionLength(0...2))))％ · \(latest.date.formatted(date: .abbreviated, time: .shortened))")
                    Text("記録元: \(latest.sourceName)")
                } else {
                    Text("読み込める体脂肪率記録がありません。読み取り権限はヘルスケアで確認できます。")
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func writeStatusText(_ status: HKAuthorizationStatus) -> String {
        switch status {
        case .sharingAuthorized: "許可"
        case .sharingDenied: "拒否"
        case .notDetermined: "未選択"
        @unknown default: "確認できません"
        }
    }

    private func refreshHealthAccessStatus() {
        isHealthDataAvailable = HKHealthStore.isHealthDataAvailable()
        guard isHealthDataAvailable else { return }

        bodyMassWriteStatus = healthStore.authorizationStatus(for: bodyMassType)
        bodyFatWriteStatus = healthStore.authorizationStatus(for: bodyFatType)
    }

    @MainActor
    private func requestHealthAccess() async {
        guard !isRequestingHealthAccess else { return }
        refreshHealthAccessStatus()
        guard isHealthDataAvailable else { return }

        isRequestingHealthAccess = true
        healthRequestError = nil
        defer {
            refreshHealthAccessStatus()
            isRequestingHealthAccess = false
        }

        do {
            try await healthStore.requestAuthorization(
                toShare: [bodyMassType, bodyFatType],
                read: [bodyMassType, bodyFatType]
            )
            hasRequestedReadAccess = true
            await loadBodyMass()
            await loadBodyFat()
        } catch {
            healthRequestError = "権限の要求に失敗しました。もう一度お試しください。\n\(error.localizedDescription)"
        }
    }

    @MainActor
    private func loadBodyMass() async {
        guard !isLoadingBodyMass else { return }
        isLoadingBodyMass = true
        bodyMassLoadError = nil
        defer { isLoadingBodyMass = false }

        do {
            bodyMassRecords = try await bodyMassReader.load()
            hasLoadedBodyMass = true
        } catch {
            bodyMassLoadError = "体重を読み込めませんでした。もう一度お試しください。\n\(error.localizedDescription)"
        }
    }

    @MainActor
    private func loadBodyFat() async {
        guard !isLoadingBodyFat else { return }
        isLoadingBodyFat = true
        bodyFatLoadError = nil
        defer { isLoadingBodyFat = false }

        do {
            bodyFatRecords = try await bodyFatReader.load()
            hasLoadedBodyFat = true
        } catch {
            bodyFatLoadError = "体脂肪率を読み込めませんでした。もう一度お試しください。\n\(error.localizedDescription)"
        }
    }
}

