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
        let sleepToggle = app.switches["Sleep"]
        let jump = app.buttons["today-readiness-jump"]

        func showSleep(_ visible: Bool) throws {
            try fixture.tap(customize)
            _ = try XCTUnwrap(app.navigationBars["Customize Today"].waitForExistence(timeout: 8) ? true : nil)
            _ = try XCTUnwrap(sleepToggle.waitForExistence(timeout: 8) ? sleepToggle : nil)
            if (sleepToggle.value as? String == "1") != visible { sleepToggle.tap() }
            try fixture.tap(app.buttons["Close"])
        }

        // Leave the shared simulator with the default layout whatever happens.
        addTeardownBlock { @MainActor in
            guard !sleepLink.exists else { return }
            try? showSleep(true)
        }

        for _ in 0..<6 where !sleepLink.exists { app.swipeUp() }
        XCTAssertTrue(sleepLink.exists, "Sleep is visible with the default layout.")
        app.swipeDown()

        try showSleep(false)
        for _ in 0..<6 { app.swipeUp() }
        XCTAssertFalse(sleepLink.exists, "The hidden Sleep card must leave Today.")

        app.terminate()
        app.launch()
        try fixture.tap(app.tabBars.buttons["Today"])
        XCTAssertTrue(app.buttons["today-primary-action"].waitForExistence(timeout: 12))
        for _ in 0..<6 { app.swipeUp() }
        XCTAssertFalse(sleepLink.exists, "The hidden choice must survive relaunch.")

        // The quick actions do not depend on the card layout.
        for _ in 0..<6 where !jump.isHittable { app.swipeDown() }
        try fixture.tap(jump)
        XCTAssertTrue(app.navigationBars["Morning jump"].waitForExistence(timeout: 8))
    }
}
