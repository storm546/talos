import XCTest

final class TalosLaunchTests: XCTestCase {
    @MainActor
    func testOpenOfflineTimerFromTraining() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()

        let training = app.tabBars.buttons["Training"]
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        app.buttons["Timers"].tap()
        XCTAssertTrue(app.navigationBars["Interval timer"].waitForExistence(timeout: 5))
    }
}
