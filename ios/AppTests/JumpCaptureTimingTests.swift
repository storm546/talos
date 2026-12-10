import CoreMedia
@testable import Talos
import XCTest

final class JumpCaptureTimingTests: XCTestCase {
    func testFixedCaptureAcceptsCorrectCadenceAndRejectsSlowOrDroppedFrames() {
        let steady = (0..<120).map { CMTime(value: Int64($0), timescale: 60) }
        XCTAssertTrue(JumpCaptureTiming.matches(steady, duration: 2, rate: 60))
        XCTAssertFalse(JumpCaptureTiming.matches(steady, duration: 2, rate: 120))
        XCTAssertFalse(JumpCaptureTiming.matches(steady, duration: 3, rate: 60))

        var dropped = steady
        dropped.remove(at: 60)
        XCTAssertFalse(JumpCaptureTiming.matches(dropped, duration: 2, rate: 60))
    }
}
