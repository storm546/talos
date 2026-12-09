import Foundation
@testable import TalosCore
import XCTest

final class ReadinessJumpTests: XCTestCase {
    func testReadinessUploadPreservesCameraDayAndStableMetricsOnlyPayload() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-09T22:15:00Z"))
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 7_200))
        let attempt = try ReadinessJumpSubmission(metricsJSON: metrics(warnings: []),
            observation: ReadinessJumpObservation(date: start, timeZone: zone))
        let stored = try JSONDecoder().decode(ReadinessJumpSubmission.self, from: JSONEncoder().encode(attempt))
        XCTAssertEqual(stored.id, attempt.id)
        XCTAssertEqual(stored.body, attempt.body)
        XCTAssertEqual(stored.day, "2026-12-10")
        XCTAssertEqual(stored.disposition, .valid)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: stored.body) as? [String: Any])
        XCTAssertEqual(fields["test"] as? String, "readiness")
        XCTAssertEqual(fields["client_id"] as? String, stored.id.uuidString.lowercased())
        XCTAssertEqual(fields["observed_at"] as? String, "2026-12-10T00:15:00+02:00")
        XCTAssertEqual(fields["observation_source"] as? String, "camera")
        XCTAssertTrue(fields["fppa_peak_l"] is NSNull)
        XCTAssertNil(fields["landmarks"])
        XCTAssertNil(fields["media_path"])
    }

    func testWarningsAndImportedClipDateDoNotQualifyForBestJump() throws {
        let observation = ReadinessJumpObservation(date: Date(), timeZone: .gmt)
        for warning in ["uncertain_timing", "manual_edges", "single_leg_view"] {
            let item = try ReadinessJumpSubmission(metricsJSON: metrics(warnings: [warning]), observation: observation)
            XCTAssertEqual(item.disposition, .uncertain)
        }
        let imported = try ReadinessJumpSubmission(metricsJSON: metrics(warnings: []), observation: nil)
        XCTAssertNil(imported.day)
        XCTAssertEqual(imported.disposition, .unknownDate)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: imported.body) as? [String: Any])
        XCTAssertEqual(fields["observation_source"] as? String, "unknown")
        XCTAssertNil(fields["observed_at"])
        XCTAssertThrowsError(try ReadinessJumpSubmission(metricsJSON: metrics(warnings: ["no_flight_detected"]),
                                                         observation: observation))
    }

    func testReadinessReadsServerBestValidAndExcludedCounts() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let date = try decoder.decode(ReadinessJumpDay.self, from: Data("""
        {"day":"2026-12-09","status":"take_care","factors":[
          {"key":"adjustment","value":"Travel","state":"flagged"},
          {"key":"jump","value":25,"trials":2,"excluded":1,"state":"worse","threshold":2.5,
           "baseline":{"n":8,"needed":7,"ready":true,"mean":30.5}}
        ]}
        """.utf8))
        XCTAssertEqual(date.jump.value, 25)
        XCTAssertEqual(date.jump.trials, 2)
        XCTAssertEqual(date.jump.excluded, 1)
        XCTAssertEqual(date.jump.baseline.mean, 30.5)
    }

    private func metrics(warnings: [String]) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "test": "cmj", "fps": 60, "flight_time_ms": 400, "jump_height_cm": 19.61,
            "knee_flexion_contact_l": 16, "knee_flexion_contact_r": 16, "knee_flexion_peak_l": 61,
            "knee_flexion_peak_r": 63, "fppa_peak_l": NSNull(), "fppa_peak_r": NSNull(),
            "knee_ankle_ratio": 1.1, "flexion_asymmetry_pct": 2.4, "quality": 0.94,
            "warnings": warnings, "landmarks": [[0, 0, 0]], "media_path": "/local.mp4"
        ])
    }
}
