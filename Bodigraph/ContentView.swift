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
    @State private var postSaveNotice: String?
    @State private var bodyMassWriteStatus: HKAuthorizationStatus = .notDetermined
    @State private var bodyFatWriteStatus: HKAuthorizationStatus = .notDetermined
    @StateObject private var recordsStore = HealthRecordsStore()

    private let healthStore = HKHealthStore()
    private let recordWriter = HealthRecordWriter()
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
                    if let postSaveNotice {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(postSaveNotice)
                            Button("表示を再読み込み") {
                                Task { await refreshDisplayAndClearNotice() }
                            }
                        }
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                    bodyMassSection
                    bodyFatSection

                    if recordsStore.hasLoadedBodyMass && recordsStore.hasLoadedBodyFat
                        && recordsStore.bodyMassLoadError == nil && recordsStore.bodyFatLoadError == nil
                        && recordsStore.bodyMassRecords.isEmpty && recordsStore.bodyFatRecords.isEmpty {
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
                RecordEntryView { values in
                    try await saveRecord(values)
                }
            }
            .sheet(isPresented: $showingGoalSettings) {
                GoalSettingsView()
            }
            .onAppear(perform: refreshHealthAccessStatus)
            .task {
                await refreshDisplayAndClearNotice()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    refreshHealthAccessStatus()
                    if !isRequestingHealthAccess {
                        Task { await refreshDisplayAndClearNotice() }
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
                Task { await recordsStore.refreshBodyMass() }
            }
            .buttonStyle(.bordered)
            .disabled(!isHealthDataAvailable || recordsStore.isLoadingBodyMass || isRequestingHealthAccess)

            if recordsStore.isLoadingBodyMass {
                ProgressView("体重を読み込んでいます")
            }
            if let error = recordsStore.bodyMassLoadError {
                Text(error)
                    .foregroundStyle(.red)
            }
            if recordsStore.hasLoadedBodyMass {
                Text("\(recordsStore.bodyMassLoadError == nil ? "読み込んだ体重記録" : "前回の結果（体重）"): \(recordsStore.bodyMassRecords.count)件")

                if let latest = recordsStore.bodyMassRecords.last {
                    Text("最新: \(latest.kilograms.formatted(.number.precision(.fractionLength(0...2)))) kg · \(latest.date.formatted(date: .abbreviated, time: .shortened))")
                    Text("記録元: \(latest.sourceName)")
                } else if recordsStore.bodyMassLoadError == nil {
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
                Task { await recordsStore.refreshBodyFat() }
            }
            .buttonStyle(.bordered)
            .disabled(!isHealthDataAvailable || recordsStore.isLoadingBodyFat || isRequestingHealthAccess)

            if recordsStore.isLoadingBodyFat {
                ProgressView("体脂肪率を読み込んでいます")
            }
            if let error = recordsStore.bodyFatLoadError {
                Text(error)
                    .foregroundStyle(.red)
            }
            if recordsStore.hasLoadedBodyFat {
                Text("\(recordsStore.bodyFatLoadError == nil ? "読み込んだ体脂肪率記録" : "前回の結果（体脂肪率）"): \(recordsStore.bodyFatRecords.count)件")

                if let latest = recordsStore.bodyFatRecords.last {
                    Text("最新: \(latest.percentage.formatted(.number.precision(.fractionLength(0...2))))％ · \(latest.date.formatted(date: .abbreviated, time: .shortened))")
                    Text("記録元: \(latest.sourceName)")
                } else if recordsStore.bodyFatLoadError == nil {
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
    private func saveRecord(_ values: RecordEntryValues) async throws {
        let workflow = RecordSaveWorkflow(
            save: { try await recordWriter.save($0) },
            refresh: {
                await recordsStore.refreshAll()
                return recordsStore.bodyMassLoadError == nil && recordsStore.bodyFatLoadError == nil
            }
        )

        switch try await workflow.run(values) {
        case .savedAndRefreshed:
            postSaveNotice = nil
        case .savedRefreshFailed:
            postSaveNotice = "ヘルスケアへの保存は完了しましたが、表示を更新できませんでした。再保存せず、表示を再読み込みしてください。"
        }
    }

    @MainActor
    private func refreshDisplayAndClearNotice() async {
        await recordsStore.refreshAll()
        if recordsStore.bodyMassLoadError == nil && recordsStore.bodyFatLoadError == nil {
            postSaveNotice = nil
        }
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
            await refreshDisplayAndClearNotice()
        } catch {
            healthRequestError = "権限の要求に失敗しました。もう一度お試しください。\n\(error.localizedDescription)"
        }
    }

}

