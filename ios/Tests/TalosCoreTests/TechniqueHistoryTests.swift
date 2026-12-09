import Foundation
@testable import TalosCore
import XCTest

final class TechniqueHistoryTests: XCTestCase {
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    func testJumpRowsAreFlattenedAndKeepCaptureDateDistinctFromSyncDate() throws {
        let payload = Data("""
        [
          {"id": 8, "athlete_id": 1, "created_at": "2026-12-09T05:10:00+00:00",
           "test": "cmj", "fps": 60, "flight_time_ms": 400, "jump_height_cm": 19.61,
           "knee_flexion_peak_l": 93.5, "knee_flexion_peak_r": 96.2,
           "session_id": null, "client_id": null, "observation_source": "camera",
           "observed_local_day": "2026-12-08", "observed_at": "2026-12-08T23:10:00+02:00",
           "warnings": ["uncertain_timing"]},
          {"id": 7, "athlete_id": 1, "created_at": "2026-12-08T12:00:00+00:00",
           "test": "drop_jump", "fps": 30, "flight_time_ms": null, "jump_height_cm": null,
           "warnings": ["no_flight_detected"]}
        ]
        """.utf8)
        let rows = try decoder.decode([JumpHistoryEntry].self, from: payload)

        XCTAssertEqual(rows.map(\.id), [8, 7])
        XCTAssertEqual(rows[0].observedLocalDay, "2026-12-08")
        XCTAssertEqual(rows[0].createdAt, "2026-12-09T05:10:00+00:00")
        XCTAssertEqual(rows[0].estimatedHeight, 19.61)
        XCTAssertEqual(rows[0].warnings, ["uncertain_timing"])
        XCTAssertNil(rows[1].observationSource)
        XCTAssertFalse(rows[1].hasFlight)
        XCTAssertNil(rows[1].estimatedHeight)
    }

    func testFormRowsPreserveCountsUnclearRepReasonsAndCatalogueKeys() throws {
        let payload = Data("""
        [
          {"id": 12, "athlete_id": 1, "created_at": "2026-12-09T07:00:00+00:00",
           "exercise": "lunge", "side": "L", "view": "side", "mode": "reps", "source": "live",
           "summary": {"repetition_count": 1, "partial_count": 0, "unclear_count": 1},
           "warnings": ["unclear_reps"], "repetitions": [
             {"index": 1, "status": "complete", "reasons": [], "descent_time_ms": 500,
              "checks": {"knee_angle": 90.5, "torso_tilt": null}},
             {"index": 2, "status": "unclear", "reasons": ["tracking_gap"], "checks": null}
           ]},
          {"id": 11, "athlete_id": 1, "created_at": "2026-12-08T07:00:00+00:00",
           "exercise": "plank", "side": null, "view": "side", "warnings": [], "repetitions": [],
           "summary": {"repetition_count": 0, "partial_count": 0, "unclear_count": 0,
                       "hold_ms": 45000, "in_band_ms": 30000}}
        ]
        """.utf8)
        let rows = try decoder.decode([FormHistoryEntry].self, from: payload)

        XCTAssertEqual(rows[0].summary.repetitionCount, 1)
        XCTAssertEqual(rows[0].summary.unclearCount, 1)
        XCTAssertEqual(rows[0].repetitions[0].checks?["knee_angle"] ?? nil, 90.5)
        XCTAssertEqual(rows[0].repetitions[0].descentTimeMs, 500)
        XCTAssertEqual(rows[0].repetitions[1].reasons, ["tracking_gap"])
        XCTAssertNil(rows[0].repetitions[1].checks)
        XCTAssertTrue(rows[1].isHold)
        XCTAssertEqual(rows[1].summary.inBandMs, 30000)
        XCTAssertNil(rows[1].source)
    }

    func testFormCatalogueReturnsBilingualLabelsAndUnits() throws {
        let payload = Data("""
        {"id": "lunge", "name_en": "Reverse lunge", "name_bg": "Напад назад",
         "checks": [{"key": "knee_angle", "label_en": "Knee angle", "label_bg": "Ъгъл в коляното", "unit": "°"}]}
        """.utf8)
        let exercise = try decoder.decode(FormHistoryExercise.self, from: payload)

        XCTAssertEqual(exercise.name(language: "bg"), "Напад назад")
        XCTAssertEqual(exercise.checks.first?.label(language: "en"), "Knee angle")
        XCTAssertEqual(exercise.checks.first?.unit, "°")
    }
}
