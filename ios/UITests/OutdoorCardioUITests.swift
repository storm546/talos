import XCTest

final class OutdoorCardioUITests: XCTestCase {
    @MainActor
    func testGuestOpensOutdoorCardioAndSelectsAnActivity() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        let technique = app.tabBars.buttons["Technique"]
        XCTAssertTrue(technique.waitForExistence(timeout: 10))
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
    }
}
