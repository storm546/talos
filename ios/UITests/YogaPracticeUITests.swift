import XCTest

final class YogaPracticeUITests: XCTestCase {
    @MainActor
    func testOfflineYogaCuesAndStandingPreview() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()

        let training = app.tabBars.buttons["Training"]
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        tap(app.buttons["yoga-training-link"], in: app)
        if app.buttons["yoga-end"].exists { tap(app.buttons["yoga-end"], in: app) }

        tap(app.buttons["yoga-seated"], in: app)
        XCTAssertTrue(app.staticTexts["Step 1 of 3"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-skip"], in: app)
        XCTAssertTrue(app.staticTexts["Ease your shoulders"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-previous"], in: app)
        XCTAssertTrue(app.staticTexts["Step 1 of 3"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-end"], in: app)

        tap(app.buttons["yoga-standing"], in: app)
        XCTAssertTrue(app.staticTexts["Small knee bend"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["yoga-skip"].exists)
        tap(app.buttons["yoga-next"], in: app)
        XCTAssertTrue(app.staticTexts["Practice ended"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-return"], in: app)

        tap(app.buttons["yoga-quiet"], in: app)
        tap(app.buttons["yoga-next"], in: app)
        XCTAssertTrue(app.staticTexts["Notice something nearby"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-end"], in: app)
        XCTAssertTrue(app.buttons["yoga-seated"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        for _ in 0..<4 {
            if element.isHittable {
                element.tap()
                return
            }
            app.swipeUp()
        }
        XCTFail("Could not reach \(element)")
    }
}
