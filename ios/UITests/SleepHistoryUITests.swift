import XCTest

final class SleepHistoryUITests: XCTestCase {
    @MainActor
    func testTodayOpensSleepHistoryAndTheCheckInEditor() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        // Seeded athlete 5 has bedtime and wake times for the last 28 days.
        try fixture.signIn(athlete: 5, name: "Даниел Стоянов")

        let today = app.tabBars.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: 8))
        today.tap()
        let link = app.buttons["today-sleep-history"]
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 12))
        link.tap()

        XCTAssertTrue(app.navigationBars["Sleep"].waitForExistence(timeout: 8))
        let nights = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Nights with times")).firstMatch
        XCTAssertTrue(nights.waitForExistence(timeout: 12), "The club check-ins must produce sleep averages.")
        let range = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Bedtime")).firstMatch
        XCTAssertTrue(range.exists, "A recent night must show its bedtime and wake time.")

        let edit = app.buttons["sleep-open-check-in"]
        XCTAssertTrue(edit.isHittable)
        edit.tap()
        XCTAssertTrue(app.textFields["Bedtime (HH:mm)"].waitForExistence(timeout: 8),
                      "The existing check-in editor must open with the sleep fields.")
        XCTAssertTrue(app.textFields["Wake time (HH:mm)"].exists)
    }
}
