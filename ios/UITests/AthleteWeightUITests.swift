import Foundation
import XCTest

final class AthleteWeightUITests: XCTestCase {
    @MainActor
    func testAthleteLogsWeightAndRefetchesDiary() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        let link = app.buttons["profile-athlete-weight"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()
        XCTAssertTrue(app.buttons["athlete-weight-add"].waitForExistence(timeout: 8))
        app.buttons["athlete-weight-add"].tap()
        let field = app.textFields["athlete-weight-kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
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
        link.tap()
        XCTAssertTrue(app.staticTexts["Latest trend"].exists || app.staticTexts["Weight trend (kg)"].waitForExistence(timeout: 12))
        for _ in 0..<4 {
            if row.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 12), "The existing club weight must appear after relaunch.")
    }
}
