import Foundation
import os
@testable import Talos
import XCTest

final class RecordedJumpAnalyzerTests: XCTestCase {
    func testReorderedVideoRunsMediaPipeAndFindsNoPerson() async throws {
        XCTAssertTrue(RecordedJumpAnalyzer.isAvailable, "Talos app must bundle the Android Heavy model")
        let fixture = try video("reordered")

        let furthest = OSAllocatedUnfairLock(initialState: 0.0)
        do {
            _ = try await RecordedJumpAnalyzer.analyze(url: fixture, test: "cmj") { progress in
                furthest.withLock { $0 = max($0, progress) }
            }
            XCTFail("The test pattern does not contain a person")
        } catch {
            XCTAssertEqual(error as? RecordedJumpError, .noPerson, "MediaPipe must initialize and process the clip")
            XCTAssertGreaterThan(furthest.withLock { $0 }, 0.9, "The fixture must exercise the actual video inference loop")
        }
    }

    func testExplicitAndroidCaptureRateRejectsSlowMotionBeforeInference() async throws {
        XCTAssertTrue(RecordedJumpAnalyzer.isAvailable)
        let fixture = try video("slowmotion")

        do {
            _ = try await RecordedJumpAnalyzer.analyze(url: fixture, test: "cmj") { _ in
                XCTFail("The explicit capture-rate mismatch must be refused before pose analysis")
            }
            XCTFail("Capture at 120 fps played at 30 fps changes measured time")
        } catch {
            XCTAssertEqual(error as? RecordedJumpError, .unsupportedTiming)
        }
    }

    private func video(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "mp4"))
    }
}
