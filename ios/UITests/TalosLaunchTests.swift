import XCTest

final class TalosLaunchTests: XCTestCase {
    @MainActor
    func testGuestShoppingListSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        func openList() {
            app.launch()
            app.tabBars.buttons["Food"].tap()
            app.buttons["Shopping list"].tap()
        }
        openList()
        let item = "Oats " + String(UUID().uuidString.prefix(6))
        let field = app.textFields["shopping-item-input"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(item)
        app.buttons["shopping-add"].tap()
        let row = app.buttons.matching(identifier: "shopping-item-toggle")
            .matching(NSPredicate(format: "label == %@", item)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.terminate()
        openList()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let remove = app.buttons["shopping-remove-checked"]
        XCTAssertTrue(row.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(remove.isEnabled)
        remove.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
    }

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
