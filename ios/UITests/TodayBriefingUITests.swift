import XCTest

final class TodayBriefingUITests: XCTestCase {
    @MainActor
    func testAthleteExpandsDailyBriefingFromToday() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn()
        try fixture.tap(app.tabBars.buttons["Today"])

        let expand = app.buttons["today-briefing-expand"]
        for _ in 0..<4 where !expand.isHittable { app.swipeUp() }
        try fixture.tap(expand)
        let briefing = app.staticTexts["today-briefing-text"]
        XCTAssertTrue(briefing.waitForExistence(timeout: 8))
        XCTAssertTrue(briefing.label.contains("Review the planned work and log what you complete."))
        XCTAssertTrue(app.staticTexts["Written by the club’s language model."].exists)
        XCTAssertEqual(expand.label, "Show less")
    }
}
