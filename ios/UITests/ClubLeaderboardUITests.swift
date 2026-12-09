import Foundation
import XCTest

final class ClubLeaderboardUITests: XCTestCase {
    @MainActor
    func testAthleteLeaderboardOptInNeedsCoachForMinor() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn(athlete: 7, name: "Мартин Колев")

        let link = app.buttons["profile-leaderboard"]
        _ = try XCTUnwrap(link.wait(for: \.isHittable, toEqual: true, timeout: 10) ? link : nil)
        link.tap()

        let choice = app.switches["leaderboard-opt-in"]
        let blocked = app.staticTexts["Your coach must confirm before you appear because you are under 18."]
        XCTAssertTrue(choice.waitForExistence(timeout: 12))
        XCTAssertEqual(choice.value as? String, "0")
        choice.tap()
        XCTAssertTrue(blocked.waitForExistence(timeout: 12))
        XCTAssertEqual(choice.value as? String, "1")
        XCTAssertTrue(app.staticTexts["You are not on the leaderboard for this period."].exists)

        app.terminate()
        app.launch()
        try app.open(XCTUnwrap(URL(string: "talos://tool/leaderboard")))
        XCTAssertTrue(blocked.waitForExistence(timeout: 12))
        XCTAssertEqual(choice.value as? String, "1")
        choice.tap()
        let optedOut = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: choice)
        XCTAssertEqual(XCTWaiter.wait(for: [optedOut], timeout: 12), .completed)
        XCTAssertFalse(blocked.exists)
    }
}
