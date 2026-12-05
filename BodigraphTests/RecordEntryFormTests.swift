import XCTest
@testable import Bodigraph

final class RecordEntryValidationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    func testAcceptsTwoDecimalsAndPastDateWithoutRounding() {
        let past = now.addingTimeInterval(-86_400)
        let result = validate(date: past, weight: "70.25", bodyFat: "20.50")

        XCTAssertEqual(result.values?.date, past)
        XCTAssertEqual(result.values?.weightKilograms, Decimal(string: "70.25"))
        XCTAssertEqual(result.values?.bodyFatPercentage, Decimal(string: "20.50"))
    }

    func testRejectsEmptyMalformedOverPrecisionAndOutOfRangeValues() {
        let invalidWeights = ["", "-1", "70.123", "1e2", "0.99", "500.01", "nan"]
        for weight in invalidWeights {
            let result = validate(weight: weight, bodyFat: "20")
            XCTAssertNil(result.values, "Accepted invalid weight: \(weight)")
            XCTAssertNotNil(result.weightError)
        }

        let invalidFat = ["", "-1", "20.123", "0", "100", "abc"]
        for fat in invalidFat {
            let result = validate(weight: "70", bodyFat: fat)
            XCTAssertNil(result.values, "Accepted invalid body fat: \(fat)")
            XCTAssertNotNil(result.bodyFatError)
        }
    }

    func testAcceptsRangeBoundariesAndLocaleDecimalSeparator() {
        let lower = validate(weight: "1.00", bodyFat: "0.01")
        let upper = validate(weight: "500.00", bodyFat: "99.99")
        let comma = RecordEntryValidation(
            date: now, weightText: "70,25", bodyFatText: "20,50",
            now: now, locale: Locale(identifier: "de_DE")
        )

        XCTAssertNotNil(lower.values)
        XCTAssertNotNil(upper.values)
        XCTAssertEqual(comma.values?.weightKilograms, Decimal(string: "70.25"))
        XCTAssertEqual(comma.values?.bodyFatPercentage, Decimal(string: "20.50"))
    }

    func testRejectsFutureDate() {
        let result = validate(date: now.addingTimeInterval(1), weight: "70", bodyFat: "20")
        XCTAssertNil(result.values)
        XCTAssertNotNil(result.dateError)
    }

    private func validate(date: Date? = nil, weight: String, bodyFat: String) -> RecordEntryValidation {
        RecordEntryValidation(
            date: date ?? now, weightText: weight, bodyFatText: bodyFat,
            now: now, locale: Locale(identifier: "ja_JP")
        )
    }
}

@MainActor
final class RecordEntryFormStateTests: XCTestCase {
    func testInvalidInputNeverStartsSave() async {
        let form = RecordEntryFormState(date: Date().addingTimeInterval(-1))
        form.weightText = "70.123"
        form.bodyFatText = "20"

        let saved = await form.submit { _ in XCTFail("Invalid input reached save") }

        XCTAssertFalse(saved)
        XCTAssertFalse(form.isSaving)
    }

    func testConcurrentSubmissionRunsSaveOnlyOnce() async {
        let form = validForm()
        let gate = SaveGate()
        let first = Task { await form.submit { _ in await gate.save() } }
        await gate.waitForFirstCall()

        let second = await form.submit { _ in await gate.save() }
        XCTAssertFalse(second)
        XCTAssertTrue(form.isSaving)
        let calls = await gate.calls
        XCTAssertEqual(calls, 1)

        await gate.release()
        let firstResult = await first.value
        XCTAssertTrue(firstResult)
        XCTAssertFalse(form.isSaving)
    }

    func testFailureAllowsRetry() async {
        let form = validForm()
        let first = await form.submit { _ in throw NSError(domain: "test", code: 1) }
        XCTAssertFalse(first)
        XCTAssertNotNil(form.saveError)
        XCTAssertFalse(form.isSaving)

        let second = await form.submit { _ in }
        XCTAssertTrue(second)
        XCTAssertNil(form.saveError)
    }

    private func validForm() -> RecordEntryFormState {
        let form = RecordEntryFormState(date: Date().addingTimeInterval(-1))
        form.weightText = "70.25"
        form.bodyFatText = "20.50"
        return form
    }
}

private actor SaveGate {
    private(set) var calls = 0
    private var continuation: CheckedContinuation<Void, Never>?

    func save() async {
        calls += 1
        await withCheckedContinuation { continuation = $0 }
    }

    func waitForFirstCall() async {
        while calls == 0 { await Task.yield() }
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}
