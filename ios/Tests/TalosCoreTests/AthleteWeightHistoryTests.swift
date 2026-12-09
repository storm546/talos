import Foundation
import XCTest
@testable import TalosCore

final class AthleteWeightHistoryTests: XCTestCase {
    func testWindowUsesInclusiveLocalDiaryDaysAcrossDaylightSavings() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-03-29T22:30:00Z")
        let sofia = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        let window = AthleteWeightHistory.Window(through: now, period: .week, timeZone: sofia)
        XCTAssertEqual(window.from, "2026-03-24")
        XCTAssertEqual(window.through, "2026-03-30")
        let utc = AthleteWeightHistory.Window(through: now, period: .month, timeZone: .gmt)
        XCTAssertEqual(utc.from, "2026-02-28")
        XCTAssertEqual(utc.through, "2026-03-29")
    }

    func testRecentEditorMatchesServerWindowEvenWhenLocalDateDiffers() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-03-29T00:30:00Z")
        let west = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let range = AthleteWeightHistory.editableDates(now: now, timeZone: west)
        XCTAssertEqual(talosDay(range.lowerBound, timeZone: west), "2026-02-27")
        XCTAssertEqual(talosDay(range.upperBound, timeZone: west), "2026-03-28")
        let boundary = try XCTUnwrap(AthleteWeightHistory.date("2026-02-27", timeZone: west))
        XCTAssertEqual(HealthWeightWrite(date: boundary, kg: 73, now: now, timeZone: west)?.day, "2026-02-27")
        XCTAssertNil(HealthWeightWrite(date: boundary.addingTimeInterval(-1), kg: 73, now: now, timeZone: west))
        XCTAssertNil(AthleteWeightHistory.date("2026-02-30"))
        XCTAssertNil(AthleteWeightHistory.date("2026-02-27T00:00:00Z"))
    }

    func testHistoryKeepsRealReadingsAndServerTrendSeparateAndValidatesOwnerAndWindow() throws {
        let json = """
        {"athlete_id":5,"weights":[{"day":"2026-03-29","kg":79.5,"trend_kg":79.7},
         {"day":"2026-03-27","kg":80,"trend_kg":79.9}],
         "trend":[{"day":"2026-03-29","trend_kg":79.7},{"day":"2026-03-28","trend_kg":79.8},
         {"day":"2026-03-27","trend_kg":79.9}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let history = try decoder.decode(AthleteWeightHistory.self, from: Data(json.utf8))
        let end = try XCTUnwrap(AthleteWeightHistory.date("2026-03-29"))
        let window = AthleteWeightHistory.Window(through: end, period: .week, timeZone: .gmt)
        let ordered = try history.validated(window: window, athlete: 5)
        XCTAssertEqual(ordered.weights.map(\.day), ["2026-03-27", "2026-03-29"])
        XCTAssertEqual(ordered.trend.map(\.day), ["2026-03-27", "2026-03-28", "2026-03-29"])
        XCTAssertNil(ordered.knownWeights["2026-03-28"])
        XCTAssertEqual(ordered.knownWeights["2026-03-29"], 79.5)
        XCTAssertThrowsError(try history.validated(window: window, athlete: 6))
        let shorter = AthleteWeightHistory.Window(through: end.addingTimeInterval(-86_400), period: .week, timeZone: .gmt)
        XCTAssertThrowsError(try history.validated(window: shorter, athlete: 5))
    }
}
