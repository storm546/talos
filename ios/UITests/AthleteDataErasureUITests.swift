import XCTest

final class AthleteDataErasureUITests: XCTestCase {
    private let fixtureAthleteName = "Erasure Fixture"
    private let email = "athlete8@fixture.invalid"

    @MainActor
    func testCancelKeepsSessionAndEraseSignsOutDurably() throws {
        executionTimeAllowance = 420
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 8, name: fixtureAthleteName, email: email)

        // Positive control: the seeded weigh-in must exist before erasure.
        try openWeights(app)
        XCTAssertTrue(weighIn(app).waitForExistence(timeout: 12), "The seeded 81.4 kg weigh-in must be visible before erasure.")
        app.navigationBars.firstMatch.buttons.firstMatch.tap()

        let profile = app.tabBars.buttons["Profile"]
        let erase = try revealEraseButton(app)
        erase.tap()
        let dialog = try confirmationAlert(app)
        dialog.buttons["profile-erase-cancel"].tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 8))
        XCTAssertTrue(erase.waitForExistence(timeout: 8), "Cancel must keep the athlete on the signed-in profile.")
        XCTAssertTrue(app.staticTexts[fixtureAthleteName].exists, "Cancel must keep the athlete signed in.")
        XCTAssertFalse(app.buttons["Sign in"].exists)

        erase.tap()
        let confirm = try confirmationAlert(app)
        confirm.buttons["profile-erase-confirm"].tap()
        XCTAssertTrue(app.buttons["Sign in"].firstMatch.waitForExistence(timeout: 20),
                      "Erase and sign out must return the app to guest mode.")

        app.terminate()
        app.launch()
        profile.tap()
        XCTAssertTrue(app.buttons["Sign in"].firstMatch.waitForExistence(timeout: 8),
                      "Guest state must survive an app relaunch after erasure.")
        XCTAssertFalse(app.staticTexts[fixtureAthleteName].exists)

        // Signing in again proves the server erased the data, not only the local session.
        try fixture.signIn(athlete: 8, name: fixtureAthleteName, email: email)
        try openWeights(app)
        // The add button renders before the fetch finishes; the empty-history text proves the loaded state.
        XCTAssertTrue(app.staticTexts["No weigh-ins for this period."].waitForExistence(timeout: 20),
                      "The weight history must load empty before checking that the seeded weigh-in is gone.")
        XCTAssertFalse(weighIn(app).exists, "The seeded weigh-in must be gone after erasure.")
    }

    @MainActor
    private func openWeights(_ app: XCUIApplication) throws {
        app.tabBars.buttons["Profile"].tap()
        let link = app.buttons["profile-athlete-weight"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()
    }

    @MainActor
    private func weighIn(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "81.4 kg")).firstMatch
    }

    @MainActor
    private func revealEraseButton(_ app: XCUIApplication) throws -> XCUIElement {
        let erase = app.buttons["profile-erase-athlete-data"]
        for _ in 0..<5 where !erase.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(erase.isHittable, "The profile must offer Erase and sign out.")
        return erase
    }

    @MainActor
    private func confirmationAlert(_ app: XCUIApplication) throws -> XCUIElement {
        let alert = app.alerts["Erase athlete data?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 8), "Erase must ask for confirmation before deleting data.")
        XCTAssertTrue(alert.buttons["profile-erase-cancel"].exists, "The confirmation must offer Cancel.")
        XCTAssertTrue(alert.buttons["profile-erase-confirm"].exists, "The confirmation must offer Erase and sign out.")
        return alert
    }
}
