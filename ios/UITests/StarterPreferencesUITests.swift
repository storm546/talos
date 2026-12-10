import XCTest

final class StarterPreferencesUITests: XCTestCase {
    @MainActor
    func testGuestChoiceSurvivesRelaunchAndClearRemovesIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]

        // The saved topic is the only one that should be on; the label is the localized topic name.
        let asthma = { app.switches["Asthma"] }

        openPreferences(in: app)
        addTeardownBlock { @MainActor in
            self.terminateIfRunning(app)
        }
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        if asthma().value as? String == "1" { asthma().tap() }
        asthma().tap()
        XCTAssertEqual(asthma().value as? String, "1")
        app.buttons["starter-preferences-save"].tap()
        XCTAssertTrue(app.staticTexts["Saved on this phone."].waitForExistence(timeout: 5))

        app.terminate()
        openPreferences(in: app)
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        XCTAssertEqual(asthma().value as? String, "1", "The saved topic must be restored after relaunch.")

        clearPreferences(in: app)
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        XCTAssertEqual(asthma().value as? String, "0")

        app.terminate()
        openPreferences(in: app)
        XCTAssertTrue(asthma().waitForExistence(timeout: 5))
        XCTAssertEqual(asthma().value as? String, "0", "Clearing must stay cleared after relaunch.")
    }

    @MainActor
    func testGuestSimpleTodayRemembersMealChoiceUntilUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        let simpleToday = app.switches["Simple Today screen"]
        let save = app.buttons["starter-preferences-save"]
        let today = app.tabBars.buttons["Today"]
        let food = app.buttons["today-starter-food"]
        let pick = app.buttons["starter-food-pick"]
        let undo = app.buttons["starter-food-undo"]

        openPreferences(in: app)
        clearPreferences(in: app)
        addTeardownBlock { @MainActor in
            guard app.state == .runningForeground else { return }
            defer { self.terminateIfRunning(app) }
            app.terminate()
            self.openPreferences(in: app)
            self.clearPreferences(in: app)
            today.tap()
            XCTAssertTrue(app.buttons["Strength toolkit"].waitForExistence(timeout: 5))
        }

        for _ in 0..<4 where !simpleToday.isHittable { app.swipeDown() }
        XCTAssertEqual(simpleToday.value as? String, "0")
        simpleToday.tap()
        XCTAssertEqual(simpleToday.value as? String, "1")
        for _ in 0..<4 where !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.staticTexts["Saved on this phone."].waitForExistence(timeout: 5))

        today.tap()
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        food.tap()
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        pick.tap()

        XCTAssertTrue(food.waitForExistence(timeout: 5))
        food.tap()
        XCTAssertTrue(app.staticTexts["You picked a meal for today."].waitForExistence(timeout: 5))
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(pick.exists)
        undo.tap()

        XCTAssertTrue(food.waitForExistence(timeout: 5))
        food.tap()
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.exists)
    }

    @MainActor
    private func terminateIfRunning(_ app: XCUIApplication) {
        let state = app.state
        guard state != .notRunning, state != .unknown else { return }
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "Talos must stop before the next test.")
    }

    @MainActor
    private func openPreferences(in app: XCUIApplication) {
        app.launch()
        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        profile.tap()
        let entry = app.buttons["profile-starter-preferences"]
        for _ in 0..<4 where !entry.exists { app.swipeUp() }
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        XCTAssertTrue(app.buttons["starter-preferences-save"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func clearPreferences(in app: XCUIApplication) {
        let clear = app.buttons["starter-preferences-clear"]
        for _ in 0..<4 where !clear.isHittable { app.swipeUp() }
        clear.tap()
        let confirm = app.buttons["Clear"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }
}
