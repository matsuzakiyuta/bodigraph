import SwiftUI

struct RecordEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = RecordEntryFormState()
    @State private var hasEditedWeight = false
    @State private var hasEditedBodyFat = false
    @FocusState private var focusedField: InputField?

    let onSave: ((RecordEntryValues) async throws -> Void)?

    init(onSave: ((RecordEntryValues) async throws -> Void)? = nil) {
        self.onSave = onSave
    }

    private enum InputField: Hashable {
        case weight
        case bodyFat
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("記録日時") {
                    DatePicker("日時", selection: $form.date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    if let error = form.validation.dateError {
                        validationMessage(error)
                    }
                }

                Section("測定値") {
                    LabeledContent("体重") {
                        HStack(spacing: 4) {
                            TextField("例: 70.25", text: $form.weightText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("体重 kg")
                                .focused($focusedField, equals: .weight)
                            Text("kg")
                        }
                    }
                    if hasEditedWeight, let error = form.validation.weightError {
                        validationMessage(error)
                    }

                    LabeledContent("体脂肪率") {
                        HStack(spacing: 4) {
                            TextField("例: 20.50", text: $form.bodyFatText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("体脂肪率 %")
                                .focused($focusedField, equals: .bodyFat)
                            Text("%")
                        }
                    }
                    if hasEditedBodyFat, let error = form.validation.bodyFatError {
                        validationMessage(error)
                    }

                    Text("両方必須。体重 1.00〜500.00 kg、体脂肪率 0.01〜99.99%。小数第2位まで入力できます。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let onSave {
                    Section {
                        Button {
                            Task {
                                if await form.submit(onSave) { dismiss() }
                            }
                        } label: {
                            if form.isSaving {
                                ProgressView("保存中")
                            } else {
                                Text("保存")
                            }
                        }
                        .disabled(form.validation.values == nil || form.isSaving)

                        if let error = form.saveError {
                            validationMessage(error)
                        }
                    }
                }
            }
            .disabled(form.isSaving)
            .onChange(of: form.weightText) { _, _ in hasEditedWeight = true }
            .onChange(of: form.bodyFatText) { _, _ in hasEditedBodyFat = true }
            .navigationTitle("記録入力")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { dismiss() }
                        .disabled(form.isSaving)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { focusedField = nil }
                }
            }
            .interactiveDismissDisabled(form.isSaving)
        }
    }

    private func validationMessage(_ message: String) -> some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(.red)
    }
}
