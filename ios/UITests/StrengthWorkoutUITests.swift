import Foundation
import XCTest

final class StrengthWorkoutUITests: XCTestCase {
    @MainActor
    func testAthleteWorkoutResumesAfterRelaunchAndSavesCompletedSet() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn()

        let launch = app.tabBars.buttons["Training"]
        XCTAssertTrue(launch.waitForExistence(timeout: 15))
        func openWorkout() {
            launch.tap()
            let history = app.buttons["Workout history"]
            XCTAssertTrue(history.waitForExistence(timeout: 10))
            history.tap()
            let track = app.buttons["strength-tracking-link"]
            XCTAssertTrue(track.waitForExistence(timeout: 10))
            track.tap()
        }
        openWorkout()
        let start = app.buttons["strength-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let title = app.textFields["strength-title"]
        let label = "Strength test " + String(UUID().uuidString.prefix(6))
        replace(label, field: title, app: app)
        scrollToTap(app.buttons["strength-add-exercise"], in: app)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Back squat")
        let squat = app.buttons["Back squat"]
        XCTAssertTrue(squat.waitForExistence(timeout: 12))
        squat.tap()

        let reps = app.textFields["strength-set-reps"].firstMatch
        scrollToTap(reps, in: app)
        reps.typeText("5")
        app.buttons["Done"].firstMatch.tap()

        let camera = app.buttons["workout-form-open"].firstMatch
        scrollToTap(camera, in: app)
        XCTAssertTrue(app.staticTexts["Back squat · Set 1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["live-form-open"].exists)
        XCTAssertFalse(app.buttons["workout-form-use-reps"].exists)
        app.navigationBars["Squat"].buttons["Cancel"].tap()
        XCTAssertTrue(reps.waitForExistence(timeout: 8))
        XCTAssertEqual(reps.value as? String, "5")

        app.terminate()
        app.launch()
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        openWorkout()
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.value as? String, label)
        XCTAssertTrue(reps.waitForExistence(timeout: 8))
        XCTAssertEqual(reps.value as? String, "5")
        scrollToTap(app.buttons["strength-set-completion"].firstMatch, in: app)
        let skipRest = app.buttons["Skip rest"]
        if skipRest.exists { skipRest.tap() }
        scrollToTap(app.buttons["strength-finish"], in: app)
        let saved = app.staticTexts["Workout saved to your club."]
        for _ in 0..<4 where !saved.exists { app.swipeDown() }
        XCTAssertTrue(saved.waitForExistence(timeout: 15))

        app.navigationBars.buttons.firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()
        let set = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Set 1", "Set 1,")).firstMatch
        XCTAssertTrue(set.waitForExistence(timeout: 10))
    }

    @MainActor
    private func replace(_ value: String, field: XCUIElement, app: XCUIApplication) {
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        let count = (field.value as? String)?.count ?? 0
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + value)
        app.buttons["Done"].firstMatch.tap()
    }

    @MainActor
    private func scrollToTap(_ item: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if item.isHittable { item.tap(); return }
            app.swipeUp()
        }
        XCTFail("Could not reach \(item).")
    }
}
