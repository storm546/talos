import Foundation
import XCTest

final class WorkoutTemplateUITests: XCTestCase {
    @MainActor
    func testAthleteAddsProgramWorkoutsToTemplates() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 2, name: "Борис Петров")
        try fixture.tap(app.tabBars.buttons["Training"])
        try fixture.tap(app.buttons["Workout history"])
        try fixture.tap(app.buttons["strength-tracking-link"])

        let templates = app.buttons["workout-templates-link"]
        for _ in 0..<4 where !templates.isHittable { app.swipeUp() }
        try fixture.tap(templates)
        try fixture.tap(app.buttons["workout-programs-link"])
        try fixture.tap(app.buttons["workout-program-home"])
        XCTAssertTrue(app.navigationBars["Home, no equipment"].waitForExistence(timeout: 8))
        try fixture.tap(app.buttons["workout-program-adopt"])
        XCTAssertTrue(app.staticTexts["Workout templates added: 1"].waitForExistence(timeout: 12))

        try fixture.tap(app.navigationBars["Home, no equipment"].buttons.firstMatch)
        try fixture.tap(app.navigationBars["Workout programs"].buttons.firstMatch)
        XCTAssertTrue(app.buttons["У дома без уреди"].waitForExistence(timeout: 12))
    }

    @MainActor
    func testAthleteStartsFromTemplateAndSavesCompletedSetsAsPrivateTemplate() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 4, name: "Виктория Георгиева")
        try fixture.tap(app.tabBars.buttons["Training"])
        try fixture.tap(app.buttons["Workout history"])
        try fixture.tap(app.buttons["strength-tracking-link"])

        let templates = app.buttons["workout-templates-link"]
        for _ in 0..<4 where !templates.isHittable { app.swipeUp() }
        try fixture.tap(templates)
        try fixture.tap(app.buttons["Fixture superset template"])
        let start = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "workout-template-start-")).firstMatch
        try fixture.tap(start)

        let title = app.textFields["strength-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 12))
        XCTAssertEqual(title.value as? String, "Fixture superset template")
        let reps = app.textFields["strength-set-reps"].firstMatch
        XCTAssertTrue(reps.waitForExistence(timeout: 8))
        XCTAssertEqual(reps.value as? String, "5")
        XCTAssertEqual(app.textFields["strength-set-load"].firstMatch.value as? String, "45.0")

        let complete = app.buttons["strength-set-completion"].firstMatch
        for _ in 0..<3 where !complete.isHittable { app.swipeUp() }
        try fixture.tap(complete)
        XCTAssertFalse(app.buttons["Skip"].exists, "The rest timer waits for the other exercise in the superset.")

        let finish = app.buttons["strength-finish"]
        for _ in 0..<8 where !finish.isHittable { app.swipeUp() }
        try fixture.tap(finish)
        let save = app.buttons["workout-template-save"]
        for _ in 0..<4 where !save.isHittable { app.swipeUp() }
        try fixture.tap(save)
        XCTAssertTrue(app.staticTexts["Private workout template saved."].waitForExistence(timeout: 12))
    }
}
