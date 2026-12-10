import Foundation
import XCTest

final class ClubLeaderboardUITests: XCTestCase {
    @MainActor
    func testAthleteLeaderboardOptInNeedsCoachForMinor() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 7, name: "Мартин Колев")

        let link = app.buttons["profile-leaderboard"]
        _ = try XCTUnwrap(link.wait(for: \.isHittable, toEqual: true, timeout: 10) ? link : nil)
        link.tap()

        let choice = app.buttons["leaderboard-opt-in"]
        let blocked = app.staticTexts["Your coach must confirm before you appear because you are under 18."]
        _ = try XCTUnwrap(choice.waitForExistence(timeout: 12) ? choice : nil)
        XCTAssertFalse(choice.isSelected)
        try fixture.tap(choice)
        XCTAssertTrue(blocked.waitForExistence(timeout: 12))
        XCTAssertTrue(choice.isSelected)
        XCTAssertTrue(app.staticTexts["You are not on the leaderboard for this period."].exists)

        app.terminate()
        app.launch()
        try app.open(XCTUnwrap(URL(string: "talos://tool/leaderboard")))
        XCTAssertTrue(blocked.waitForExistence(timeout: 12))
        XCTAssertTrue(choice.isSelected)
        try fixture.tap(choice)
        let optedOut = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == YES AND selected == NO"),
            object: choice
        )
        XCTAssertEqual(XCTWaiter.wait(for: [optedOut], timeout: 12), .completed)
        XCTAssertFalse(blocked.exists)
    }
}
