import XCTest
@testable import TalosCore

final class YogaPracticeTests: XCTestCase {
    func testSeatedAndQuietAdvanceSkipPreviousAndRestore() throws {
        for option: YogaPractice.Option in [.seated, .quiet] {
            var practice = YogaPractice(option: option)
            practice.previous()
            XCTAssertEqual(practice.stepIndex, 0)
            XCTAssertEqual(practice.currentCue?.instructionKey, "yoga.\(option.rawValue).settle")
            practice.next()
            let restored = try XCTUnwrap(YogaPractice(activity: XCTUnwrap(practice.activity)))
            XCTAssertEqual(restored, practice)
            XCTAssertEqual(restored.currentCue?.instructionKey,
                           option == .seated ? "yoga.seated.shoulders" : "yoga.quiet.notice")
            practice.previous()
            XCTAssertEqual(practice.stepIndex, 0)
            practice.next()
            practice.next()
            XCTAssertEqual(practice.currentCue?.instructionKey, "yoga.rest.instruction")
            practice.next()
            XCTAssertTrue(practice.finished)
            XCTAssertNil(practice.activity)
            XCTAssertNil(practice.currentCue)
        }
    }

    func testSupportedStandingPreviewsAllCuesAndCannotRestoreAnIntermediateStep() {
        var practice = YogaPractice(option: .standing)
        XCTAssertTrue(practice.option.showsAllCues)
        XCTAssertEqual(practice.option.cues.map(\.instructionKey),
                       ["yoga.standing.settle", "yoga.standing.knees", "yoga.standing.rest"])
        XCTAssertNil(practice.currentCue)
        XCTAssertEqual(YogaPractice(activity: "standing:0"), practice)
        XCTAssertNil(YogaPractice(activity: "standing:1"))
        XCTAssertNil(YogaPractice(activity: "quiet:3"))
        XCTAssertNil(YogaPractice(activity: "seated:-1"))
        practice.next()
        XCTAssertTrue(practice.finished)
        XCTAssertNil(practice.activity)
    }
}
