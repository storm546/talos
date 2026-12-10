import Foundation
import XCTest

final class AthleteWeightUITests: XCTestCase {
    @MainActor
    func testAthleteLogsWeightAndRefetchesDiary() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        let link = app.buttons["profile-athlete-weight"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        tap(link, in: app)
        let addWeight = app.buttons["athlete-weight-add"]
        XCTAssertTrue(addWeight.waitForExistence(timeout: 8))
        tap(addWeight, in: app)
        let editorBar = app.navigationBars["Log weigh-in"]
        _ = try XCTUnwrap(editorBar.waitForExistence(timeout: 8) ? editorBar : nil,
                          "The manual weigh-in editor must show its \"Log weigh-in\" navigation bar.")
        let field = app.textFields["athlete-weight-kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 8),
                      "athlete-weight-kg not found after tapping add; hierarchy: \(app.debugDescription)")
        field.tap()
        field.typeText("87.3")
        app.buttons["athlete-weight-save"].tap()
        let receipt = app.alerts["Weigh-in saved"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 12))
        receipt.buttons["Done"].tap()

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "87.3 kg")).firstMatch
        for _ in 0..<4 {
            if row.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 12), "The saved weigh-in must come back in the club response.")
        app.terminate()
        app.launch()
        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        tap(link, in: app)
        XCTAssertTrue(app.staticTexts["Latest trend"].exists || app.staticTexts["Weight trend (kg)"].waitForExistence(timeout: 12))
        for _ in 0..<4 {
            if row.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 12), "The existing club weight must appear after relaunch.")
    }

    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.isHittable {
                element.tap()
                return
            }
            if !element.exists { _ = element.waitForExistence(timeout: 1) }
            if !element.isHittable { app.swipeUp() }
        }
        XCTFail("Could not reach \(element).")
    }
}
