import XCTest

final class OutdoorCardioUITests: XCTestCase {
    @MainActor
    func testGuestOpensOutdoorCardioAndSelectsAnActivity() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        let move = app.tabBars.buttons["Move"]
        XCTAssertTrue(move.waitForExistence(timeout: 10))
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Today", "Move", "Food", "Profile"])
        move.tap()
        let technique = app.buttons["training-technique-link"]
        XCTAssertTrue(technique.waitForExistence(timeout: 8))
        technique.tap()
        let cardio = app.buttons["outdoor-cardio-link"]
        XCTAssertTrue(cardio.waitForExistence(timeout: 8))
        cardio.tap()
        XCTAssertTrue(app.navigationBars["Outdoor cardio"].waitForExistence(timeout: 8))
        let walking = app.segmentedControls["cardio-activity"].buttons["Walk"]
        XCTAssertTrue(walking.waitForExistence(timeout: 8))
        walking.tap()
        XCTAssertTrue(walking.isSelected)
        XCTAssertFalse(app.buttons["cardio-stop"].exists)
        XCTAssertFalse(app.buttons["cardio-save"].exists)

        app.buttons["phone-walk-link"].tap()
        XCTAssertTrue(app.navigationBars["Walk with iPhone"].waitForExistence(timeout: 8))
        let choices = [
            app.buttons["phone-walk-start"], app.buttons["phone-walk-finish"],
            app.staticTexts["Step counting is unavailable on this device."],
            app.staticTexts["Motion & Fitness access is blocked for Talos."]
        ]
        XCTAssertTrue(choices.contains { $0.exists })
        XCTAssertFalse(app.buttons["cardio-start"].exists)
    }
}
