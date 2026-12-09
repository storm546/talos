import Foundation
@testable import TalosCore
import XCTest

final class FieldMeasurementTests: XCTestCase {
    func testSpeedMeasurementValidatesServerLimitsAndOnlySavesMetrics() throws {
        let metrics = #"{"kind":"reaction","time_ms":157,"precision_ms":16.7,"fps":59.88,"frames":[0,1]}"#
        let trial = try FieldMeasurement(metricsJSON: Data(metrics.utf8), tool: .reaction)
        XCTAssertEqual(trial.timeMs, 157)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: trial.body) as? [String: Any])
        XCTAssertEqual(Set(payload.keys), ["kind", "time_ms", "precision_ms", "fps", "client_id"])
        let invalid = metrics.replacingOccurrences(of: "157", with: "35")
        XCTAssertThrowsError(try FieldMeasurement(metricsJSON: Data(invalid.utf8), tool: .reaction))
        XCTAssertThrowsError(try FieldMeasurement(metricsJSON: Data(metrics.utf8), tool: .sprint))
    }

    func testRangeOfMotionQueueEncodesOnlyMeasurementsWithStableIdentity() throws {
        let bytes = Data("""
        {"kind":"rom","joint":"knee_flexion","view":"side","left_deg":49.5,"right_deg":null,
         "error_deg":10,"quality":0.95,"warnings":[],"landmarks":[1,2],"video":"local.mov"}
        """.utf8)
        let result = try FieldMeasurement(metricsJSON: bytes, tool: .knee)
        let saved = try JSONDecoder().decode(FieldMeasurement.self, from: JSONEncoder().encode(result))
        XCTAssertEqual(saved.id, result.id)
        XCTAssertEqual(saved.leftDeg, 49.5)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: saved.body) as? [String: Any])
        XCTAssertNil(payload["landmarks"])
        XCTAssertNil(payload["video"])
        XCTAssertEqual(payload["client_id"] as? String, result.id.uuidString.lowercased())
        XCTAssertThrowsError(try FieldMeasurement(metricsJSON: bytes, tool: .balance))
    }
}
