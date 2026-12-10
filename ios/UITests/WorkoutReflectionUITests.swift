import Foundation
import XCTest

final class WorkoutReflectionUITests: XCTestCase {
    @MainActor
    func testAthleteReflectionSavesEditsAndDeletesInWeekHistory() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn()

        app.tabBars.buttons["Training"].tap()
        tap(app.buttons["Workout history"], in: app)
        tap(app.buttons["strength-tracking-link"], in: app)
        tap(app.buttons["strength-start"], in: app)

        let title = app.textFields["strength-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap()
        let count = (title.value as? String)?.count ?? 0
        let name = "Reflection " + String(UUID().uuidString.prefix(6))
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + name)
        app.buttons["Done"].firstMatch.tap()
        tap(app.buttons["workout-reflection-before"], in: app)
        tap(app.buttons["Steady"], in: app)

        tap(app.buttons["strength-add-exercise"], in: app)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Back squat")
        tap(app.buttons["Back squat"], in: app)
        let reps = app.textFields["strength-set-reps"].firstMatch
        tap(reps, in: app)
        reps.typeText("5")
        app.buttons["Done"].firstMatch.tap()
        tap(app.buttons["strength-set-completion"].firstMatch, in: app)
        let skip = app.buttons["Skip rest"]
        if skip.exists { skip.tap() }
        tap(app.buttons["strength-finish"], in: app)
        let saved = app.staticTexts["Workout saved to your club."]
        for _ in 0..<4 where !saved.exists { app.swipeDown() }
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        tap(app.buttons["workout-reflection-after"], in: app)
        tap(app.buttons["Manageable"], in: app)

        app.terminate()
        app.launch()
        let today = app.tabBars.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        today.tap()
        tap(app.buttons["today-week-overview"], in: app)
        let reflection = app.buttons["workout-reflection-edit"].firstMatch
        if !reflection.waitForExistence(timeout: 12) { tap(app.buttons["week-prev"], in: app) }
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10),
                      "reflection row '\(name)' not found after relaunch; hierarchy: \(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Before training · Steady"].exists)
        XCTAssertEqual(reflection.label, "After training · Manageable")
        guard tap(reflection, in: app) else { return }
        XCTAssertTrue(app.navigationBars["How did the workout feel?"].waitForExistence(timeout: 8))

        let remove = app.buttons["workout-reflection-remove"]
        guard tap(remove, in: app) else { return }
        guard waitForRemoveAlert(in: app) else { return }
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        guard tap(app.buttons["workout-reflection-cancel"], in: app) else { return }
        XCTAssertTrue(reflection.waitForExistence(timeout: 5))
        XCTAssertEqual(reflection.label, "After training · Manageable")
        guard tap(reflection, in: app) else { return }
        guard tap(app.buttons["Too hard"], in: app) else { return }
        let changed = app.buttons.matching(NSPredicate(format: "label == %@", "After training · Too hard")).firstMatch
        XCTAssertTrue(changed.waitForExistence(timeout: 8))

        guard tap(app.buttons["week-reflection-history"], in: app) else { return }
        let history = app.navigationBars["Workout reflections"]
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        guard tap(reflection, in: app) else { return }
        XCTAssertTrue(app.navigationBars["How did the workout feel?"].waitForExistence(timeout: 8))
        guard tap(remove, in: app) else { return }
        guard waitForRemoveAlert(in: app) else { return }
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 8))
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["After a workout, you can save how it felt."].waitForExistence(timeout: 8))
        XCTAssertFalse(reflection.exists)
    }

    @MainActor
    private func waitForRemoveAlert(in app: XCUIApplication) -> Bool {
        let alert = app.alerts.firstMatch
        guard alert.waitForExistence(timeout: 8) else {
            XCTFail("Remove confirmation alert did not appear.")
            return false
        }
        return true
    }

    @discardableResult
    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<5 {
            if element.isHittable {
                element.tap()
                return true
            }
            if !element.exists { _ = element.waitForExistence(timeout: 1) }
            if !element.isHittable { app.swipeUp() }
        }
        XCTFail("Could not reach \(element).")
        return false
    }
}
