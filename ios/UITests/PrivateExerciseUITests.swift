import XCTest

final class PrivateExerciseUITests: XCTestCase {
    @MainActor
    func testAthleteCreatesPrivateExerciseFromPickerAndAddsIt() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn()

        let training = app.tabBars.buttons["Training"]
        XCTAssertTrue(training.waitForExistence(timeout: 15))
        training.tap()
        let history = app.buttons["Workout history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let track = app.buttons["strength-tracking-link"]
        XCTAssertTrue(track.waitForExistence(timeout: 10))
        track.tap()
        let start = app.buttons["strength-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let add = app.buttons["strength-add-exercise"]
        for _ in 0..<4 where !add.isHittable { app.swipeUp() }
        add.tap()

        let create = app.buttons["private-exercise-new"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()

        let save = app.buttons["private-exercise-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        let issue = app.staticTexts["private-exercise-issue"]
        XCTAssertTrue(issue.waitForExistence(timeout: 5))
        XCTAssertEqual(issue.label, "Enter an exercise name of up to 100 characters.")

        let name = "Cable fly " + String(UUID().uuidString.prefix(6))
        let field = app.textFields["private-exercise-name"]
        field.tap()
        field.typeText(name)
        save.tap()

        XCTAssertTrue(app.staticTexts["private-exercise-saved"].waitForExistence(timeout: 15))
        let row = app.buttons[name]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(create.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 8))

        let discard = app.buttons["Discard"]
        for _ in 0..<4 where !discard.isHittable { app.swipeUp() }
        try fixture.tap(discard)
        let confirmation = app.alerts["Discard this workout draft?"]
        try fixture.tap(confirmation.buttons["Discard"])
        XCTAssertTrue(start.waitForExistence(timeout: 8))
    }
}
