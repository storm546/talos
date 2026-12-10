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
        try revealOptIn(choice, in: app)
        XCTAssertFalse(choice.isSelected)
        try fixture.tap(choice)
        XCTAssertTrue(blocked.waitForExistence(timeout: 12))
        XCTAssertTrue(choice.isSelected)
        XCTAssertTrue(app.staticTexts["You are not on the leaderboard for this period."].exists)

        app.terminate()
        app.launch()
        try app.open(XCTUnwrap(URL(string: "talos://tool/leaderboard")))
        try revealOptIn(choice, in: app)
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

    @MainActor
    private func revealOptIn(_ choice: XCUIElement, in app: XCUIApplication) throws {
        _ = try XCTUnwrap(choice.waitForExistence(timeout: 12) ? choice : nil)
        let list = app.collectionViews.containing(.button, identifier: "leaderboard-opt-in").firstMatch
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        for _ in 0..<4 where !choice.isHittable {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        }
    }
}
