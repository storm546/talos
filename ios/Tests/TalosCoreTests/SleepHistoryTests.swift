import Foundation
import XCTest
@testable import TalosCore

final class SleepHistoryTests: XCTestCase {
    private func rows(_ json: String) throws -> [SleepHistory.Row] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([SleepHistory.Row].self, from: Data(json.utf8))
    }

    func testAveragesMissingNightsAndMidnightRollover() throws {
        let history = try SleepHistory(rows: rows("""
        [{"day":"2026-03-29","athlete_id":5,"bedtime":"23:30","wake_time":"07:00"},
         {"day":"2026-03-23","bedtime":"22:00","wake_time":"06:00"},
         {"day":"2026-03-22","bedtime":"22:00","wake_time":"06:00"},
         {"day":"2026-03-10","bedtime":"00:30","wake_time":"08:30"},
         {"day":"2026-03-09","bedtime":"bad","wake_time":"08:30"},
         {"day":"2026-03-08","bedtime":null,"wake_time":null}]
        """), through: "2026-03-29", athlete: 5)
        XCTAssertEqual(history.nights.map(\.day), ["2026-03-10", "2026-03-22", "2026-03-23", "2026-03-29"])
        // Window is today-6 inclusive (Android parity): 03-23 is recent, 03-22 is reference.
        XCTAssertEqual(history.nights.last?.minutes, 450)
        XCTAssertEqual(history.recentCount, 2)
        XCTAssertEqual(history.recentAverageMinutes, 465)
        XCTAssertEqual(history.referenceCount, 2)
        XCTAssertEqual(history.referenceAverageMinutes, 480)
        XCTAssertEqual(history.recentDays, ["2026-03-29", "2026-03-28", "2026-03-27", "2026-03-26",
                                            "2026-03-25", "2026-03-24", "2026-03-23"])
    }

    func testEmptyHistoryHasNoAverages() throws {
        let history = try SleepHistory(rows: [], through: "2026-03-29", athlete: 5)
        XCTAssertNil(history.recentAverageMinutes)
        XCTAssertNil(history.referenceAverageMinutes)
        XCTAssertEqual(history.recentDays.count, 7)
    }

    func testTimeParsingIsStrictHourMinute() {
        XCTAssertEqual(SleepHistory.duration(bedtime: "23:59", wakeTime: "00:01"), 2)
        XCTAssertEqual(SleepHistory.duration(bedtime: "07:00", wakeTime: "07:00"), 0)
        for bad in ["24:00", "7:00", "07:60", "07:00:00", "ab:cd", "", "+1:00"] {
            XCTAssertNil(SleepHistory.duration(bedtime: bad, wakeTime: "07:00"), bad)
        }
    }

    func testRejectsWrongAccountOutOfRangeDuplicateAndBadDays() throws {
        let ok = #"{"day":"2026-03-29","bedtime":"22:00","wake_time":"06:00"}"#
        func build(_ json: String, through: String = "2026-03-29") throws -> SleepHistory {
            try SleepHistory(rows: rows(json), through: through, athlete: 5)
        }
        XCTAssertNoThrow(try build("[\(ok)]"))
        XCTAssertNoThrow(try build(#"[{"day":"2026-02-23","bedtime":"22:00","wake_time":"06:00"}]"#))
        XCTAssertThrowsError(try build(#"[{"day":"2026-03-29","athlete_id":6,"bedtime":"22:00","wake_time":"06:00"}]"#))
        XCTAssertThrowsError(try build(#"[{"day":"2026-02-22","bedtime":"22:00","wake_time":"06:00"}]"#))
        XCTAssertThrowsError(try build(#"[{"day":"2026-03-30","bedtime":"22:00","wake_time":"06:00"}]"#))
        XCTAssertThrowsError(try build("[\(ok),\(ok)]"))
        XCTAssertThrowsError(try build(#"[{"day":"2026-02-30"}]"#))
        XCTAssertThrowsError(try build("[]", through: "2026-02-30"))
    }
}
