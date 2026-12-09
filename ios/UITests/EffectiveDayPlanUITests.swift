import Foundation
import XCTest

final class EffectiveDayPlanUITests: XCTestCase {
    @MainActor
    func testAthleteAdjustsDailyPlanAndResumesPrescribedWorkout() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        let today = try XCTUnwrap(URL(string: "talos://tool/today"))
        app.open(today)
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 12))
        let dayPlan = app.buttons["today-day-plan"]
        for _ in 0..<4 where !dayPlan.isHittable { app.swipeUp() }
        try fixture.tap(dayPlan)
        let planTitle = app.staticTexts["Fixture strength plan"]
        XCTAssertTrue(planTitle.waitForExistence(timeout: 12))

        let adjust = app.buttons["day-plan-adjust"]
        let restore = app.buttons["day-plan-restore"]
        let save = app.buttons["day-plan-save"]
        try fixture.tap(adjust)
        XCTAssertTrue(app.navigationBars["Adjust today’s plan"].waitForExistence(timeout: 8))
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        XCTAssertFalse(save.isEnabled)
        try fixture.tap(app.buttons["Lighter workout"])
        XCTAssertFalse(save.isEnabled)
        try fixture.tap(app.buttons["Tired"])
        try fixture.tap(save)
        XCTAssertTrue(app.staticTexts["Lighter workout"].waitForExistence(timeout: 12))
        try fixture.tap(adjust)
        try fixture.tap(app.buttons["Rest day"].firstMatch)
        try fixture.tap(app.buttons["Short on time"])
        try fixture.tap(save)
        XCTAssertTrue(app.staticTexts["Rest day"].waitForExistence(timeout: 12))
        XCTAssertFalse(planTitle.exists)
        try fixture.tap(restore)
        XCTAssertTrue(planTitle.waitForExistence(timeout: 12))

        try fixture.tap(app.navigationBars["Track strength workout"].buttons["Today"])
        let primary = app.buttons["today-primary-action"]
        for _ in 0..<4 where !primary.isHittable { app.swipeDown() }
        XCTAssertTrue(primary.wait(for: \.label, toEqual: "Start today’s workout", timeout: 12))
        try fixture.tap(primary)
        let workoutTitle = app.textFields["strength-title"]
        XCTAssertTrue(workoutTitle.waitForExistence(timeout: 8))
        XCTAssertEqual(workoutTitle.value as? String, "Fixture strength plan")
        let reps = app.textFields["strength-set-reps"].firstMatch
        XCTAssertTrue(reps.waitForExistence(timeout: 8))
        XCTAssertEqual(reps.value as? String, "5")

        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 12))
        XCTAssertTrue(primary.wait(for: \.label, toEqual: "Resume workout", timeout: 10))
        try fixture.tap(primary)
        XCTAssertTrue(workoutTitle.waitForExistence(timeout: 8))
        XCTAssertEqual(workoutTitle.value as? String, "Fixture strength plan")
        XCTAssertEqual(reps.value as? String, "5")
    }
}
