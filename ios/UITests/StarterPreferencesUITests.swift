import XCTest

final class StarterPreferencesUITests: XCTestCase {
    @MainActor
    func testGuestChoiceSurvivesRelaunchAndClearRemovesIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]

        func openPreferences() {
            app.launch()
            let profile = app.tabBars.buttons["Profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 10))
            profile.tap()
            let entry = app.buttons["profile-starter-preferences"]
            for _ in 0..<4 where !entry.exists { app.swipeUp() }
            XCTAssertTrue(entry.waitForExistence(timeout: 8))
            entry.tap()
            XCTAssertTrue(app.buttons["starter-preferences-save"].waitForExistence(timeout: 8))
        }
        // The saved topic is the only one that should be on; the label is the localized topic name.
        let asthma = { app.switches["Asthma"] }

        openPreferences()
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        if asthma().value as? String == "1" { asthma().tap() }
        asthma().tap()
        XCTAssertEqual(asthma().value as? String, "1")
        app.buttons["starter-preferences-save"].tap()
        XCTAssertTrue(app.staticTexts["Saved on this phone."].waitForExistence(timeout: 5))

        app.terminate()
        openPreferences()
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        XCTAssertEqual(asthma().value as? String, "1", "The saved topic must be restored after relaunch.")

        app.buttons["starter-preferences-clear"].tap()
        let confirm = app.buttons["Clear"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        XCTAssertEqual(asthma().value as? String, "0")

        app.terminate()
        openPreferences()
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        XCTAssertEqual(asthma().value as? String, "0", "Clearing must stay cleared after relaunch.")
    }
}
