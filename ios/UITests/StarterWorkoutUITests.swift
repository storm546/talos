import XCTest

final class StarterWorkoutUITests: XCTestCase {
    @MainActor
    func testGuestFiveMinuteSequenceResumesAfterRelaunchAndUntrackedRouteHasNoTrackingControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        let step = { (n: Int) in app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Step \(n) of")).firstMatch }
        func openStarter() {
            app.launch()
            let link = app.buttons["today-starter-workout"]
            XCTAssertTrue(link.waitForExistence(timeout: 10))
            link.tap()
        }

        openStarter()
        let short = app.buttons["starter-workout-short"]
        XCTAssertTrue(short.waitForExistence(timeout: 5))
        XCTAssertEqual(short.label, "Start · 5-minute routine")
        short.tap()
        XCTAssertTrue(step(1).waitForExistence(timeout: 5))
        let next = app.buttons["starter-workout-done"]
        XCTAssertEqual(next.label, "Done · next step")
        next.tap()
        XCTAssertTrue(step(2).waitForExistence(timeout: 5))

        app.terminate()
        openStarter()
        XCTAssertTrue(step(2).waitForExistence(timeout: 5))

        let end = app.buttons["starter-workout-end"]
        XCTAssertEqual(end.label, "End session here")
        end.tap()
        let untracked = app.buttons["starter-workout-untracked"]
        XCTAssertTrue(untracked.waitForExistence(timeout: 5))
        XCTAssertEqual(untracked.label, "Move without tracking")
        untracked.tap()

        XCTAssertTrue(app.staticTexts["Choose what fits your recovery today. Nothing is timed, counted or recorded."]
            .waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["starter-workout-back"].exists)
        for id in ["starter-workout-short", "starter-workout-long", "starter-workout-ownPlan",
                   "starter-workout-done", "starter-workout-skip", "starter-workout-end"] {
            XCTAssertFalse(app.buttons[id].exists, id)
        }
    }
}
