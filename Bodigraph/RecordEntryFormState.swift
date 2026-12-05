import Combine
import Foundation

struct RecordEntryValues: Equatable {
    let date: Date
    let weightKilograms: Decimal
    let bodyFatPercentage: Decimal
}

struct RecordEntryValidation {
    let weightError: String?
    let bodyFatError: String?
    let dateError: String?
    let values: RecordEntryValues?

    init(date: Date, weightText: String, bodyFatText: String, now: Date = .now, locale: Locale = .current) {
        let weight = Self.parse(weightText, range: Decimal(1)...Decimal(500), locale: locale)
        let bodyFat = Self.parse(bodyFatText, range: Decimal(string: "0.01")!...Decimal(string: "99.99")!, locale: locale)

        weightError = weight.error.map { "体重: \($0)" }
        bodyFatError = bodyFat.error.map { "体脂肪率: \($0)" }
        dateError = date > now ? "未来の日時は指定できません。" : nil

        if let kilograms = weight.value, let percentage = bodyFat.value, dateError == nil {
            values = RecordEntryValues(date: date, weightKilograms: kilograms, bodyFatPercentage: percentage)
        } else {
            values = nil
        }
    }

    private static func parse(_ text: String, range: ClosedRange<Decimal>, locale: Locale) -> (value: Decimal?, error: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, "入力してください。") }

        let separator = locale.decimalSeparator ?? "."
        let normalized = separator == "." ? trimmed : trimmed.replacingOccurrences(of: separator, with: ".")
        guard normalized.range(of: #"^[0-9]+(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else {
            return (nil, "小数第2位までの数値を入力してください。")
        }
        guard range.contains(value) else {
            return (nil, "\(range.lowerBound)〜\(range.upperBound)の範囲で入力してください。")
        }
        return (value, nil)
    }
}

@MainActor
final class RecordEntryFormState: ObservableObject {
    @Published var date: Date
    @Published var weightText = ""
    @Published var bodyFatText = ""
    @Published private(set) var isSaving = false
    @Published private(set) var saveError: String?

    init(date: Date = .now) {
        self.date = date
    }

    var validation: RecordEntryValidation {
        RecordEntryValidation(date: date, weightText: weightText, bodyFatText: bodyFatText)
    }

    @discardableResult
    func submit(_ save: (RecordEntryValues) async throws -> Void) async -> Bool {
        guard !isSaving, let values = validation.values else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        do {
            try await save(values)
            return true
        } catch {
            saveError = "保存できませんでした。もう一度お試しください。\n\(error.localizedDescription)"
            return false
        }
    }
}
