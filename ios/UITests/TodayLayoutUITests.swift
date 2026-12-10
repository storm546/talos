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
        let sleepToggle = app.switches["today-layout-toggle-sleep"]
        let jump = app.buttons["today-readiness-jump"]
        let jumpScreen = app.navigationBars["Morning jump"]

        func showSleep(_ visible: Bool) throws {
            if !settings.exists { try fixture.tap(customize) }
            _ = try XCTUnwrap(settings.waitForExistence(timeout: 8) ? settings : nil)
            _ = try XCTUnwrap(sleepToggle.wait(for: \.isHittable, toEqual: true, timeout: 8) ? sleepToggle : nil)
            let value = visible ? "1" : "0"
            if sleepToggle.value as? String != value {
                // SwiftUI can expose the whole row. Tap the switch at its trailing edge.
                sleepToggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                    .withOffset(CGVector(dx: -26, dy: 0)).tap()
            }
            let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value),
                                                     object: sleepToggle)
            _ = try XCTUnwrap(XCTWaiter.wait(for: [expected], timeout: 5) == .completed ? true : nil,
                              "Sleep switch must reach value \(value) before closing Customize Today.")
            try fixture.tap(app.buttons["Close"])
            _ = try XCTUnwrap(settings.waitForNonExistence(timeout: 8) ? true : nil,
                              "Customize Today must close after saving the layout.")
        }

        // Leave the shared simulator with the default layout whatever happens.
        addTeardownBlock { @MainActor in
            if jumpScreen.exists { try fixture.tap(jumpScreen.buttons.firstMatch) }
            try showSleep(true)
        }

        _ = try XCTUnwrap(sleepLink.waitForExistence(timeout: 8) ? sleepLink : nil,
                          "Sleep is visible with the default layout.")

        try showSleep(false)
        XCTAssertTrue(sleepLink.waitForNonExistence(timeout: 8), "The hidden Sleep card must leave Today.")

        app.terminate()
        app.launch()
        try fixture.tap(app.tabBars.buttons["Today"])
        let primaryAction = app.buttons["today-primary-action"]
        _ = try XCTUnwrap(primaryAction.waitForExistence(timeout: 12) ? primaryAction : nil,
                          "Today must reload after relaunch.")
        XCTAssertTrue(sleepLink.waitForNonExistence(timeout: 8), "The hidden choice must survive relaunch.")

        // The quick actions do not depend on the card layout.
        for _ in 0..<6 where !jump.isHittable { app.swipeDown() }
        try fixture.tap(jump)
        XCTAssertTrue(jumpScreen.waitForExistence(timeout: 8))
    }
}
