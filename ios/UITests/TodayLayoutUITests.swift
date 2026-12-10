import XCTest

final class TodayLayoutUITests: XCTestCase {
    @MainActor
    func testHidingSleepCardPersistsAfterRelaunchAndKeepsQuickActions() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 7, name: "Мартин Колев")
        try fixture.tap(app.tabBars.buttons["Today"])

        let sleepLink = app.buttons["today-sleep-history"]
        let customize = app.buttons["today-customize"]
        let settings = app.navigationBars["Customize Today"]
        let sleepVisibility = app.buttons["today-layout-visibility-sleep"]
        let jump = app.buttons["today-readiness-jump"]
        let jumpScreen = app.navigationBars["Morning jump"]

        func openSettings() throws {
            if !settings.exists { try fixture.tap(customize) }
            _ = try XCTUnwrap(settings.waitForExistence(timeout: 8) ? settings : nil)
            _ = try XCTUnwrap(sleepVisibility.wait(for: \.isHittable, toEqual: true, timeout: 8)
                              ? sleepVisibility : nil)
        }

        func requireSleepVisibility(_ value: String) throws {
            let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value),
                                                     object: sleepVisibility)
            _ = try XCTUnwrap(XCTWaiter.wait(for: [expected], timeout: 5) == .completed ? true : nil,
                              "Sleep visibility button must report \(value).")
        }

        func closeSettings() throws {
            try fixture.tap(app.buttons["Close"])
            _ = try XCTUnwrap(settings.waitForNonExistence(timeout: 8) ? true : nil,
                              "Customize Today must close after saving the layout.")
        }

        // Leave the shared simulator with the default layout whatever happens.
        addTeardownBlock { @MainActor in
            if jumpScreen.exists { try fixture.tap(jumpScreen.buttons.firstMatch) }
            try openSettings()
            if sleepVisibility.value as? String == "Hidden" {
                sleepVisibility.tap()
            }
            try requireSleepVisibility("Visible")
            try closeSettings()
        }

        _ = try XCTUnwrap(sleepLink.waitForExistence(timeout: 8) ? sleepLink : nil,
                          "Sleep is visible with the default layout.")

        try openSettings()
        try requireSleepVisibility("Visible")
        sleepVisibility.tap()
        try requireSleepVisibility("Hidden")
        try closeSettings()
        XCTAssertTrue(sleepLink.waitForNonExistence(timeout: 8), "The hidden Sleep card must leave Today.")

        app.terminate()
        app.launch()
        try fixture.tap(app.tabBars.buttons["Today"])
        let primaryAction = app.buttons["today-primary-action"]
        _ = try XCTUnwrap(primaryAction.waitForExistence(timeout: 12) ? primaryAction : nil,
                          "Today must reload after relaunch.")
        try openSettings()
        try requireSleepVisibility("Hidden")
        try closeSettings()
        XCTAssertTrue(sleepLink.waitForNonExistence(timeout: 8), "The hidden choice must survive relaunch.")

        // The quick actions do not depend on the card layout.
        let tests = app.buttons["Performance tests"]
        for _ in 0..<6 where !tests.isHittable { app.swipeDown() }
        try fixture.tap(tests)
        try fixture.tap(jump)
        XCTAssertTrue(jumpScreen.waitForExistence(timeout: 8))
    }
}
