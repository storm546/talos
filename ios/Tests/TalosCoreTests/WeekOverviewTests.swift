import Foundation
import XCTest
@testable import TalosCore

final class WeekOverviewTests: XCTestCase {
    func testSofiaWeekRollsOverBeforeUTCAndKeepsYearBoundaryDates() throws {
        let mondayInSofia = try XCTUnwrap(ISO8601DateFormatter().date(from: "2025-12-28T22:15:00Z"))
        let current = WeekRange.current(at: mondayInSofia)
        XCTAssertEqual(current.id, "2026-W01")
        XCTAssertEqual(current.firstDay, "2025-12-29")
        XCTAssertEqual(current.lastDay, "2026-01-04")
        XCTAssertEqual(current.shifted(by: -1).id, "2025-W52")
        XCTAssertEqual(WeekRange(id: current.id), current)
        XCTAssertNil(WeekRange(id: "2025-W53"))
        XCTAssertNil(WeekRange(id: "2026-W1"))
        XCTAssertTrue(current.contains(current.shifted(by: -52)))
        XCTAssertFalse(current.contains(current.shifted(by: -53)))
        XCTAssertFalse(current.contains(current.shifted(by: 1)))
    }

    func testPublicAndStagePayloadsPreserveServerTotalsAndSummaryState() throws {
        let range = try XCTUnwrap(WeekRange(id: "2026-W49"))
        let publicWeek = try decode(payload)
        XCTAssertTrue(publicWeek.matches(range))
        XCTAssertFalse(publicWeek.matches(range.shifted(by: -1)))
        XCTAssertEqual(publicWeek.training.load, 12.5)
        XCTAssertNil(publicWeek.training.topExercises.first?.exercise)
        XCTAssertEqual(publicWeek.records.first?.value, 42)
        XCTAssertEqual(publicWeek.nutrition.proteinTarget, 110)
        XCTAssertEqual(publicWeek.nutrition.kcalAvg, 0)
        XCTAssertEqual(publicWeek.consistency?.checkin?.done, 6)
        XCTAssertNil(publicWeek.consistency?.training)
        XCTAssertEqual(publicWeek.readiness.takeCare, 1)
        XCTAssertNil(publicWeek.weight.endTrend)
        XCTAssertEqual(publicWeek.summary, .pending)
        XCTAssertTrue(publicWeek.hasActivity)

        let stageWeek = try decode(payload
            .replacingOccurrences(of: "\"sets\": 500", with: "\"sets\": 501")
            .replacingOccurrences(of: "\"exercise\": null", with: "\"exercise\": \"Клякане\"")
            .replacingOccurrences(of: "\"text\": null, \"phrasing\": true",
                                  with: "\"text\": \"A steady week.\", \"phrasing\": false"))
        XCTAssertEqual(stageWeek.training.sets, 501)
        XCTAssertEqual(stageWeek.training.topExercises.first?.exercise, "Клякане")
        XCTAssertEqual(stageWeek.summary, .ready("A steady week."))

        let missingReport = try decode(payload.replacingOccurrences(of: "\"phrasing\": true", with: "\"phrasing\": false"))
        XCTAssertEqual(missingReport.summary, .absent)
        XCTAssertEqual(missingReport.training.sets, 500)
        let wrongDate = try decode(payload.replacingOccurrences(of: "2026-12-06", with: "2026-12-07"))
        XCTAssertFalse(wrongDate.matches(range))
    }

    private func decode(_ source: String) throws -> WeekOverview {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(WeekOverview.self, from: Data(source.utf8))
    }

    private var payload: String {
        """
        {
            "week": "2026-W49", "from": "2026-11-30", "to": "2026-12-06",
            "training": {"days": 2, "sessions": 3, "minutes": 90, "load": 12.5, "load_previous_week": 0,
                         "sets": 500, "volume_kg": 650, "top_exercises": [{"exercise": null, "sets": 500, "volume_kg": 650}]},
            "records": [{"measure": "jump_height", "value": 42, "unit": "cm", "date": "2026-12-04T15:00:00Z",
                         "exercise": null, "name_bg": null, "name_en": null, "reps": null, "previous": {"value": 30}}],
            "checkins": {"days": 1, "wellbeing_avg": 15.5},
            "readiness": {"good": 1, "normal": 0, "take_care": 1, "still_learning": 4},
            "nutrition": {"days_logged": 1, "kcal_avg": 0, "kcal_target": null, "protein_avg": 96.5, "protein_target": 110},
            "weight": {"start_trend": null, "end_trend": null},
            "consistency": {"checkin": {"percent": 61, "done": 6, "days": 14}, "training": null,
                            "streak": {"weeks": 2, "done": 2, "target": 3, "days": [true, true, false, false, false, false, false]}},
            "text": null, "phrasing": true
        }
        """
    }
}
