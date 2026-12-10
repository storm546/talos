import XCTest

final class TalosLaunchTests: XCTestCase {
    @MainActor
    func testTodaySuggestionRespondsToCheckInAndRespectsMyChoice() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        let choose = app.buttons["everyday-choose"]
        let suggestion = app.buttons["everyday-suggestion"]
        let dismiss = app.buttons["everyday-suggestion-dismiss"]
        let restore = app.buttons["everyday-suggestion-restore"]
        let pause = app.buttons["everyday-suggestions-pause"]
        let edit = app.buttons["personal-wellbeing-edit"]
        func top() {
            for _ in 0..<7 where !choose.isHittable { app.swipeDown() }
        }
        func openCheckIn() throws {
            for _ in 0..<7 where !edit.isHittable { app.swipeUp() }
            _ = try XCTUnwrap(edit.isHittable ? edit : nil)
            edit.tap()
        }
        func setEnergy(_ number: String) throws {
            try openCheckIn()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Energy'")).firstMatch.tap()
            app.buttons[number].tap()
            app.buttons["Save check-in"].tap()
            top()
        }
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        if app.staticTexts["everyday-selected"].exists {
            choose.tap()
            app.buttons["Clear today’s choice"].tap()
        }
        if pause.exists && pause.label == "Resume Today suggestions" { pause.tap() }
        if restore.exists { restore.tap() }
        try setEnergy("2")
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        XCTAssertEqual(suggestion.label, "Take time to rest")
        dismiss.tap()
        XCTAssertFalse(suggestion.exists)
        XCTAssertTrue(restore.exists)
        app.launch()
        XCTAssertTrue(restore.waitForExistence(timeout: 10))
        XCTAssertFalse(suggestion.exists)
        restore.tap()
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        XCTAssertFalse(restore.exists)
        pause.tap()
        XCTAssertFalse(suggestion.exists)
        app.launch()
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        XCTAssertEqual(pause.label, "Resume Today suggestions")
        pause.tap()
        XCTAssertEqual(suggestion.label, "Take time to rest")
        try setEnergy("4")
        XCTAssertFalse(app.staticTexts["You rated your energy 2 out of 5 today. Would you like some time to rest?"].exists)
        try setEnergy("1")
        try openCheckIn()
        app.buttons["Delete check-in"].tap()
        top()
        XCTAssertFalse(app.staticTexts["You rated your energy 1 out of 5 today. Would you like some time to rest?"].exists)
        try setEnergy("1")
        suggestion.tap()
        XCTAssertEqual(app.staticTexts["everyday-selected"].label, "Take time to rest")
        let meal = app.buttons["today-starter-food"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertFalse(meal.isHittable && meal.frame.minY < edit.frame.minY)
        choose.tap()
        app.buttons["Make a familiar meal"].tap()
        XCTAssertEqual(app.staticTexts["everyday-selected"].label, "Make a familiar meal")
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        XCTAssertFalse(edit.isHittable && edit.frame.minY < meal.frame.minY)
        XCTAssertFalse(suggestion.exists)
        choose.tap()
        app.buttons["Clear today’s choice"].tap()
        try openCheckIn()
        app.buttons["Delete check-in"].tap()
    }

    @MainActor
    func testPersonalDayWorksWithoutClubAndSurvivesRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        let choose = app.buttons["everyday-choose"]
        _ = try XCTUnwrap(choose.waitForExistence(timeout: 10) ? choose : nil)
        choose.tap()
        let clear = app.buttons["Clear today’s choice"]
        if clear.exists { clear.tap(); choose.tap() }
        app.buttons["Go for a walk"].tap()
        app.buttons["everyday-toggle"].tap()
        app.launch()
        XCTAssertTrue(app.staticTexts["Done for today"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["everyday-selected"].label, "Go for a walk")
        app.buttons["everyday-toggle"].tap()
        XCTAssertTrue(app.buttons["Mark as done"].exists || app.buttons["everyday-toggle"].label == "Mark as done")
        choose.tap()
        clear.tap()
        XCTAssertTrue(app.buttons["everyday-choose"].exists)
        XCTAssertFalse(app.staticTexts["everyday-selected"].exists)
    }

    @MainActor
    func testGuestCanSaveWellbeingAndOpenHealthSources() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        func open(_ control: XCUIElement) throws {
            for _ in 0..<7 where !control.isHittable { app.swipeUp() }
            _ = try XCTUnwrap(control.isHittable ? control : nil)
            control.tap()
        }
        let edit = app.buttons["personal-wellbeing-edit"]
        try open(edit)
        let energy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Energy'")).firstMatch
        try open(energy)
        try open(app.buttons["4"])
        try open(app.buttons["Save check-in"])
        app.launch()
        for _ in 0..<7 where !edit.isHittable { app.swipeUp() }
        XCTAssertEqual(edit.label, "Edit today’s check-in")
        let today = app.descendants(matching: .any)["personal-wellbeing-today"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        XCTAssertTrue(today.label.contains("Energy today: 4/5"), today.label)
        try open(app.buttons["everyday-health-sources"])
        XCTAssertTrue(app.navigationBars["Apple Health"].waitForExistence(timeout: 8))
    }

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

        let training = app.tabBars.buttons["Move"]
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        app.buttons["Timers"].tap()
        XCTAssertTrue(app.navigationBars["Interval timer"].waitForExistence(timeout: 5))
    }
}
