import Foundation
import XCTest
@testable import TalosCore

final class TrainingLoadTests: XCTestCase {
    func testPublicAndStagePreserveRestAndGateIncompleteBaselines() throws {
        for stage in [false, true] {
            let data = try snapshot(stage: stage, missing: 26)
            XCTAssertTrue(data.matches(athleteId: 7, day: "2026-11-28"))
            XCTAssertFalse(data.matches(athleteId: 8, day: "2026-11-28"))
            XCTAssertFalse(data.matches(athleteId: 7, day: "2026-11-27"))
            XCTAssertEqual(data.daily[27].loggedLoad, 0)
            XCTAssertNil(data.daily[26].loggedLoad)
            XCTAssertEqual(data.loggedDays, 27)
            XCTAssertEqual(data.consecutiveDays, 1)
            XCTAssertEqual(data.lastWeekLoad, 1_500)
            XCTAssertNil(data.latestCompleteWeek)
            XCTAssertNil(data.usualWeeklyLoad)
            XCTAssertNil(data.recentToUsualRatio)
        }
    }

    func testCompleteBaselineUsesServerRatioAndDisplaysRecordedZero() throws {
        let data = try snapshot(stage: true, missing: nil)
        XCTAssertEqual(data.lastWeekLoad, 1_800)
        XCTAssertEqual(data.latestCompleteWeek?.monotony, 1.5)
        XCTAssertEqual(data.latestCompleteWeek?.strain, 2_700)
        XCTAssertEqual(data.consecutiveDays, 28)
        XCTAssertEqual(data.usualWeeklyLoad, 1_800)
        XCTAssertEqual(data.recentToUsualRatio, 0.9)
    }

    private func snapshot(stage: Bool, missing: Int?) throws -> TrainingLoad {
        let days = (0..<28).map { index in
            let day = String(format: "2026-11-%02d", index + 1)
            let rest = index == 27
            let absent = index == missing
            let value = rest || absent ? 0 : 300
            var row: [String: Any] = ["day": day, "load": value, "sessions": absent ? 0 : 1]
            if stage { row["logged_load"] = absent ? NSNull() as Any : value }
            return row
        }
        let body: [String: Any] = [
            "athlete_id": 7, "day": "2026-11-28", "daily": days,
            "weeks": [["end": "2026-11-28", "load": 1_800, "monotony": 1.5, "strain": 2_700]],
            "chronic_load": ["weekly_load": 1_800], "acute_chronic": ["ready": true, "ratio": 0.9]
        ]
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TrainingLoad.self, from: JSONSerialization.data(withJSONObject: body))
    }
}
