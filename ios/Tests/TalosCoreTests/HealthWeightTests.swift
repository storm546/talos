import Foundation
import XCTest
@testable import TalosCore

final class HealthWeightTests: XCTestCase {
    func testEditedWeightUsesLocalDiaryDateAndMinimalPayload() throws {
        let local = try XCTUnwrap(TimeZone(secondsFromGMT: -5 * 3_600))
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-10T01:00:00Z"))
        let submission = try XCTUnwrap(HealthWeightWrite(date: instant, kg: 73.5, now: instant, timeZone: local))
        XCTAssertEqual(submission.path, "/api/me/weights/2026-12-09")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(submission))
        XCTAssertEqual(json as? [String: Double], ["kg": 73.5])
    }

    func testWeightWindowUsesUTCBoundsAndRejectsInvalidValues() throws {
        let formatter = ISO8601DateFormatter()
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(formatter.date(from: "2026-12-10T23:59:00Z"))
        let first = try XCTUnwrap(formatter.date(from: "2026-11-10T10:00:00Z"))
        let tooOld = try XCTUnwrap(formatter.date(from: "2026-11-09T23:59:00Z"))
        let last = try XCTUnwrap(formatter.date(from: "2026-12-11T23:59:00Z"))
        let tooNew = try XCTUnwrap(formatter.date(from: "2026-12-12T00:00:00Z"))

        XCTAssertNotNil(HealthWeightWrite(date: first, kg: 20, now: now, timeZone: utc))
        XCTAssertNotNil(HealthWeightWrite(date: last, kg: 400, now: now, timeZone: utc))
        XCTAssertNil(HealthWeightWrite(date: tooOld, kg: 73.5, now: now, timeZone: utc))
        XCTAssertNil(HealthWeightWrite(date: tooNew, kg: 73.5, now: now, timeZone: utc))
        XCTAssertNil(HealthWeightWrite(date: now, kg: 400.01, now: now, timeZone: utc))
        XCTAssertNil(HealthWeightWrite(date: now, kg: .nan, now: now, timeZone: utc))
    }

    func testWeightInputSupportsBulgarianAndEnglishDecimals() {
        let bg = Locale(identifier: "bg_BG")
        XCTAssertEqual(HealthWeightWrite.parseKilograms(" 73,5 ", locale: bg), 73.5)
        XCTAssertEqual(HealthWeightWrite.parseKilograms("73.5", locale: bg), 73.5)
        XCTAssertEqual(HealthWeightWrite.parseKilograms("73.5", locale: Locale(identifier: "en_US")), 73.5)
        for malformed in ["73kg", "7 3", "7e1", "73,5.1", "19,9", "401", ""] {
            XCTAssertNil(HealthWeightWrite.parseKilograms(malformed, locale: bg), malformed)
        }
    }
}
