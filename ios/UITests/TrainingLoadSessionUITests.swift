import Foundation
import XCTest

final class TrainingLoadSessionUITests: XCTestCase {
    @MainActor
    func testAthleteLogsManualSessionAndConfirmsRestDay() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        app.open(try XCTUnwrap(URL(string: "talos://tool/load")))
        XCTAssertTrue(app.navigationBars["Sessions and load"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["training-load-date"].firstMatch.exists)
        tap(app.buttons["training-session-add"], in: app)
        let minutes = app.textFields["training-session-minutes"]
        let effort = app.textFields["training-session-effort"]
        tap(minutes, in: app)
        minutes.typeText("47")
        tap(effort, in: app)
        effort.typeText("9")
        tap(app.buttons["training-session-save"], in: app)

        let practice = sessionRow(containing: "47 min × effort 9 = 423", in: app)
        XCTAssertTrue(practice.waitForExistence(timeout: 18), "The manual session must refetch from the club.")
        let markRest = app.buttons["training-session-rest"]
        tap(markRest, in: app)
        let restConfirmation = app.alerts["Record a rest day?"]
        XCTAssertTrue(restConfirmation.waitForExistence(timeout: 8))
        restConfirmation.buttons["Cancel"].tap()
        let rest = sessionRow(containing: "0 min × effort 0 = 0", in: app)
        XCTAssertFalse(rest.exists)
        tap(markRest, in: app)
        restConfirmation.buttons["Record rest day"].tap()
        XCTAssertTrue(rest.waitForExistence(timeout: 18), "Confirmed rest must refetch as a zero session.")

        try delete(rest, in: app)
        try delete(practice, in: app)
    }

    @MainActor
    private func sessionRow(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.cells.containing(.any, matching: NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
                                                          "training-session-row", text)).firstMatch
    }

    @MainActor
    private func delete(_ row: XCUIElement, in app: XCUIApplication) throws {
        tap(row.buttons["training-session-delete"], in: app)
        let confirmation = app.alerts["Delete this session?"]
        _ = try XCTUnwrap(confirmation.waitForExistence(timeout: 8) ? confirmation : nil)
        confirmation.buttons["Delete session"].tap()
        XCTAssertTrue(app.staticTexts["Session deleted."].waitForExistence(timeout: 18))
        XCTAssertTrue(row.waitForNonExistence(timeout: 12))
    }

    @MainActor
    private func tap(_ control: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            if control.wait(for: \.isHittable, toEqual: true, timeout: 2) { control.tap(); return }
            app.swipeUp()
        }
        XCTFail("Could not reach \(control).")
    }
}
