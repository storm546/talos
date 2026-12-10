import XCTest

final class LiveFormUITests: XCTestCase {
    @MainActor
    func testLiveSquatShowsNoCameraStateOnSimulator() {
        #if targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        defer { app.terminate() }

        app.tabBars.buttons["Move"].tap()
        app.buttons["training-technique-link"].tap()
        let form = app.buttons["recorded-form-link"]
        XCTAssertTrue(form.waitForExistence(timeout: 10))
        form.tap()
        let squat = app.buttons["recorded-form-squat"]
        XCTAssertTrue(squat.waitForExistence(timeout: 10))
        squat.tap()
        let live = app.buttons["live-form-open"]
        XCTAssertTrue(live.waitForExistence(timeout: 10))
        live.tap()
        let unavailable = app.staticTexts["Live exercise tracking needs a camera and the on-device pose model."]
        XCTAssertTrue(unavailable.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["live-form-start"].exists)
        XCTAssertFalse(app.buttons["live-form-stop"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(live.waitForExistence(timeout: 10))
        #endif
    }
}
