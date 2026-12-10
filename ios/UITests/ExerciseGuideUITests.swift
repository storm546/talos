import XCTest

final class ExerciseGuideUITests: XCTestCase {
    @MainActor
    func testGuestFindsBackSquatAndOpensItsSteps() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        addTeardownBlock { @MainActor in
            let state = app.state
            guard state != .notRunning, state != .unknown else { return }
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "Talos must stop before the next test.")
        }

        let training = app.tabBars.buttons["Training"]
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        let link = app.buttons["training-guide-library-link"]
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()

        XCTAssertTrue(app.buttons["exercise-guide-equipment"].waitForExistence(timeout: 10))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Back squat")

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Back squat")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.navigationBars["Back squat"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["How to do it"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "1. ")).firstMatch.waitForExistence(timeout: 5))
    }
}
