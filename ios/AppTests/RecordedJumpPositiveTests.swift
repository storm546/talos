import Foundation
@testable import Talos
import TalosCore
import XCTest

final class RecordedJumpPositiveTests: XCTestCase {
    @MainActor func testTwenteJumpImportMatchesAndroidReference() async throws {
        let clip = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "twente-cmj-front", withExtension: "mp4"))
        let timing = DiagnosticTiming()
        let analysis = try await RecordedJumpAnalyzer.analyze(url: clip, test: "cmj", diagnostics: timing)
        let metrics = analysis.metrics

        XCTAssertFalse(analysis.truncated)
        XCTAssertEqual(analysis.duration, 80.0 / 33, accuracy: 0.001)
        XCTAssertEqual(analysis.aspect, 720.0 / 408, accuracy: 0.001)
        XCTAssertEqual(analysis.timestampsMs, (0..<80).map { Int64($0 * 1000 / 33) })
        XCTAssertEqual(metrics.test, "cmj")
        XCTAssertEqual(metrics.fps, 33.01, accuracy: 0.02)
        XCTAssertTrue(metrics.hasFlight)

        let takeoff = try XCTUnwrap(analysis.takeoffMs)
        let contact = try XCTUnwrap(analysis.contactMs)
        let flight = try XCTUnwrap(metrics.flightTimeMs)
        let height = try XCTUnwrap(metrics.jumpHeightCm)
        let frameMs = 1000.0 / 33
        // Android's blended estimate can lie between samples. The review markers snap to source frames.
        XCTAssertTrue(analysis.timestampsMs.contains(takeoff))
        XCTAssertTrue(analysis.timestampsMs.contains(contact))
        XCTAssertLessThan(takeoff, contact)
        XCTAssertEqual(Double(contact), 1848, accuracy: 2 * frameMs)
        XCTAssertEqual(flight, 344.79, accuracy: 2 * frameMs)
        XCTAssertEqual(Double(contact - takeoff), flight, accuracy: frameMs)
        XCTAssertEqual(height, 14.58, accuracy: 5.6)
        XCTAssertEqual(height, 9.81 * pow(flight / 1000, 2) / 8 * 100, accuracy: 0.02)
        XCTAssertGreaterThan(metrics.quality, 0.7)
        XCTAssertNotNil(metrics.kneeFlexionContactL)
        XCTAssertNotNil(metrics.kneeFlexionContactR)
        let report = timing.summary(trial: PhoneDiagnosticTrial.all[0], kind: .jump, outcome: .measured,
                                    targetRate: 30, observedRate: metrics.fps, quality: metrics.quality,
                                    platform: "iPhone simulator", appReps: nil)
        XCTAssertEqual(report.decode?.count, 80)
        XCTAssertEqual(report.pose?.count, 80)
        XCTAssertGreaterThan(try XCTUnwrap(report.pose?.p95), 0)
        XCTAssertEqual(try XCTUnwrap(report.clipMilliseconds), 80_000.0 / 33, accuracy: 1)
        XCTAssertTrue(report.completesTrial)
    }
}
