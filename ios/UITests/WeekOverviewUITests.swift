import Foundation
import XCTest

final class WeekOverviewUITests: XCTestCase {
    @MainActor
    func testAthleteWeekRestoresSelectedWeekAfterRelaunch() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn()

        func openWeek() {
            let today = app.tabBars.buttons["Today"]
            XCTAssertTrue(today.waitForExistence(timeout: 10))
            today.tap()
            let weekLink = app.buttons["today-week-overview"]
            for _ in 0..<4 where !weekLink.isHittable { app.swipeUp() }
            XCTAssertTrue(weekLink.waitForExistence(timeout: 10))
            weekLink.tap()
        }

        openWeek()
        let range = app.staticTexts["week-date-range"]
        let previous = app.buttons["week-prev"]
        let next = app.buttons["week-next"]
        XCTAssertTrue(range.waitForExistence(timeout: 8))
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        XCTAssertFalse(next.isEnabled)
        let current = range.label
        previous.tap()
        XCTAssertNotEqual(range.label, current)
        let historical = range.label

        app.terminate()
        app.launch()
        app.open(try XCTUnwrap(URL(string: "talos://tool/plans")))
        XCTAssertTrue(app.tabBars.buttons["Training"].wait(for: \.isSelected, toEqual: true, timeout: 10))
        XCTAssertTrue(range.waitForExistence(timeout: 8))
        XCTAssertEqual(range.label, historical)
        XCTAssertTrue(next.isEnabled)
        next.tap()
        XCTAssertEqual(range.label, current)
        XCTAssertFalse(next.isEnabled)

        let totals = app.descendants(matching: .any)["week-training-days"].firstMatch
        for _ in 0..<4 where !totals.isHittable { app.swipeUp() }
        XCTAssertTrue(totals.waitForExistence(timeout: 10), "The week must load training totals from the fixture.")
    }
}
