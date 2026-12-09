import Foundation
import XCTest
@testable import TalosCore

final class OutdoorCardioTests: XCTestCase {
    func testQualityFilteringAndRecoveryRejectDriftImpossibleSpeedAndUnmeasuredDistance() {
        var track = OutdoorCardioTrack(activity: .walk)
        track.add(fix(seconds: 0, meters: 0))
        track.add(fix(seconds: 1, meters: 2))
        track.add(fix(seconds: 2, meters: 45))
        track.add(fix(seconds: 3, meters: 5, accuracy: 80))
        track.add(fix(seconds: 5, meters: 15))
        track.add(fix(seconds: 4, meters: 30))
        track.add(fix(seconds: 38, meters: 250))
        track.add(fix(seconds: 48, meters: 270))
        XCTAssertEqual(track.route.map(\.count), [2, 2])
        let metrics = track.metrics(at: 51)
        XCTAssertEqual(metrics.distance, 35, accuracy: 0.001)
        XCTAssertEqual(metrics.duration, 51)
        XCTAssertEqual(metrics.averageSpeedKilometersPerHour, 35 / 51.0 * 3.6, accuracy: 0.001)
        XCTAssertNil(track.metrics(at: 0).splits.first)
    }

    func testKilometreCrossingsInterpolateAndSummaryHasNoRouteData() throws {
        var track = OutdoorCardioTrack(activity: .cycle)
        for i in 0...21 {
            track.add(fix(seconds: Double(i * 10), meters: Double(i * 100)))
        }
        let metrics = track.metrics(at: 220)
        XCTAssertEqual(metrics.distance, 2_100, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(metrics.pace), 220 / 2.1, accuracy: 0.001)
        XCTAssertEqual(metrics.splits.count, 2)
        XCTAssertEqual(metrics.splits[0], 100, accuracy: 0.001)
        XCTAssertEqual(metrics.splits[1], 100, accuracy: 0.001)

        let result = OutdoorCardioResult(metrics: metrics)
        let data = try JSONEncoder().encode(result)
        let restored = try JSONDecoder().decode(OutdoorCardioResult.self, from: data)
        XCTAssertEqual(restored, result)
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: restored.uploadBody()) as? [String: Any])
        XCTAssertEqual(Set(request.keys), ["kind", "client_id", "activity", "distance_m", "duration_s", "avg_pace_s_per_km", "splits_s"])
        XCTAssertEqual(request["client_id"] as? String, result.id.uuidString.lowercased())
        XCTAssertEqual(request["kind"] as? String, "cardio")
        XCTAssertEqual(request["activity"] as? String, "cycle")
        XCTAssertEqual(try result.uploadBody(), try restored.uploadBody())
        let stored = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let storedMetrics = try XCTUnwrap(stored["metrics"] as? [String: Any])
        XCTAssertEqual(Set(storedMetrics.keys), ["activity", "distance", "duration", "pace", "splits"])
    }

    func testStoppedAndImplausiblePaceEncodeAsNullForBothClubs() throws {
        let empty = OutdoorCardioResult(metrics: OutdoorCardioTrack(activity: .run).metrics(at: 0))
        XCTAssertEqual(empty.metrics.duration, 1)
        XCTAssertEqual(empty.metrics.distance, 0)
        let emptyPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: empty.uploadBody()) as? [String: Any])
        XCTAssertTrue(emptyPayload["avg_pace_s_per_km"] is NSNull)

        var track = OutdoorCardioTrack(activity: .walk)
        track.add(fix(seconds: 0, meters: 0))
        track.add(fix(seconds: 10, meters: 15))
        let paused = OutdoorCardioResult(metrics: track.metrics(at: 150))
        XCTAssertGreaterThan(try XCTUnwrap(paused.metrics.pace), 3_600)
        let slowedPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: paused.uploadBody()) as? [String: Any])
        XCTAssertTrue(slowedPayload["avg_pace_s_per_km"] is NSNull)
        let tooLong = OutdoorCardioResult(metrics: track.metrics(at: 86_401))
        XCTAssertThrowsError(try tooLong.uploadBody())
    }

    private func fix(seconds: Double, meters: Double, accuracy: Double = 4) -> OutdoorCardioTrack.Fix {
        OutdoorCardioTrack.Fix(elapsed: seconds, latitude: 0, longitude: meters / 6_371_000 * 180 / .pi,
                              accuracy: accuracy)
    }
}
