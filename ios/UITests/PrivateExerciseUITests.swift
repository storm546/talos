import XCTest

final class PrivateExerciseUITests: XCTestCase {
    @MainActor
    func testAthleteCreatesPrivateExerciseFromPickerAndAddsIt() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn()

        app.open(try XCTUnwrap(URL(string: "talos://tool/workout")))
        let start = app.buttons["strength-start"]
        try fixture.tap(start)
        let add = app.buttons["strength-add-exercise"]
        for _ in 0..<4 where !add.isHittable { app.swipeUp() }
        try fixture.tap(add)

        let create = app.buttons["private-exercise-new"]
        try fixture.tap(create)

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
