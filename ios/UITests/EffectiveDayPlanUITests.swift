import Foundation
import XCTest

final class EffectiveDayPlanUITests: XCTestCase {
    @MainActor
    func testAthleteAdjustsDailyPlanAndResumesPrescribedWorkout() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        let environment = ProcessInfo.processInfo.environment
        let ids = try XCTUnwrap(environment["TALOS_TEST_WORKOUT_IDS"]).split(separator: ":")
        XCTAssertEqual(ids.count, 2)
        let athleteID = try XCTUnwrap(ids.first.flatMap { Int($0) })
        let exerciseID = try XCTUnwrap(ids.last.flatMap { Int($0) })
        let owner = try XCTUnwrap(environment["TALOS_TEST_SERVER_URL"]) + "#\(athleteID)"
        app.launchArguments.append("--test-private-workout-journal")
        app.launchEnvironment["TALOS_UI_JOURNAL_OWNER"] = owner
        app.launchEnvironment["TALOS_UI_JOURNAL_ID"] = UUID().uuidString
        app.launch()
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        try openPlan(fixture)
        let planTitle = app.staticTexts["Fixture strength plan"]
        let enable = app.switches["adaptive-enable"]
        let keep = app.buttons["Keep the plan"]
        for _ in 0..<4 where !enable.isHittable { app.swipeUp() }
        XCTAssertEqual(enable.value as? String, "0")
        try setLearningSwitch(enable, expected: "1")
        XCTAssertFalse(keep.exists, "Enabling learning without a saved rating must leave the plan alone.")

        // A simulator cannot enter a past training day through the workout editor.
        // Seed that one historical observation in this test's isolated journal.
        app.launchEnvironment["TALOS_UI_JOURNAL_SEED"] = try historicalRating(owner: owner, exerciseID: exerciseID)
        app.launch()
        try openPlan(fixture)
        XCTAssertTrue(keep.waitForExistence(timeout: 10), "A recent hard rating for this routine should offer a choice.")
        let explanation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "felt too hard")).firstMatch
        XCTAssertTrue(explanation.exists)
        XCTAssertFalse(app.buttons["day-plan-restore"].exists, "A suggestion must not change the prescription.")
        try fixture.tap(keep)
        XCTAssertTrue(keep.waitForNonExistence(timeout: 8))
        app.launchEnvironment.removeValue(forKey: "TALOS_UI_JOURNAL_SEED")
        app.launch()
        try openPlan(fixture)
        XCTAssertFalse(keep.exists, "Keeping the plan should still suppress the same evidence after relaunch.")
        XCTAssertFalse(app.buttons["day-plan-restore"].exists)

        for _ in 0..<4 where !enable.isHittable { app.swipeUp() }
        XCTAssertEqual(enable.value as? String, "1")
        try setLearningSwitch(enable, expected: "0")
        for _ in 0..<4 where !app.buttons["day-plan-adjust"].isHittable { app.swipeDown() }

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

    @MainActor
    private func openPlan(_ fixture: AuthenticatedFixture) throws {
        let app = fixture.app
        app.open(try XCTUnwrap(URL(string: "talos://tool/today")))
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 12))
        let dayPlan = app.buttons["today-day-plan"]
        for _ in 0..<4 where !dayPlan.isHittable { app.swipeUp() }
        try fixture.tap(dayPlan)
        XCTAssertTrue(app.staticTexts["Fixture strength plan"].waitForExistence(timeout: 12))
    }

    @MainActor
    private func setLearningSwitch(_ control: XCUIElement, expected: String) throws {
        // SwiftUI exposes the full row as a switch. Activate its trailing thumb.
        _ = try XCTUnwrap(control.wait(for: \.isHittable, toEqual: true, timeout: 8) ? control : nil)
        control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -26, dy: 0)).tap()
        let value = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: control)
        _ = try XCTUnwrap(XCTWaiter.wait(for: [value], timeout: 8) == .completed ? expected : nil,
                          "The learning switch must persist the requested value.")
    }

    private func historicalRating(owner: String, exerciseID: Int) throws -> String {
        let startedAt = Date(timeIntervalSinceNow: -3 * 86_400)
        let day = String(ISO8601DateFormatter().string(from: startedAt).prefix(10))
        let workout: [String: Any] = [
            "id": UUID().uuidString, "startedAt": startedAt.timeIntervalSinceReferenceDate,
            "day": day, "title": "Fixture strength plan", "fingerprint": Data([1]).base64EncodedString(),
            "exerciseIDs": [exerciseID]
        ]
        let entry: [String: Any] = ["workout": workout, "after": "tooHard"]
        let data = try JSONSerialization.data(withJSONObject: ["owner": owner, "entries": [entry]])
        return String(decoding: data, as: UTF8.self)
    }

}
