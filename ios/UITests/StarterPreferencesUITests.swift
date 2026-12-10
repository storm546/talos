import XCTest

final class StarterPreferencesUITests: XCTestCase {
    @MainActor
    func testGuestChoiceSurvivesRelaunchAndClearRemovesIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]

        let asthma = app.switches["starter-preferences-topic-asthma"].firstMatch

        addTeardownBlock { @MainActor in
            try self.terminateIfRunning(app)
        }
        app.launch()
        try openPreferences(in: app)
        try reveal(asthma, in: app, centered: true)
        if asthma.value as? String == "1" { try toggle(asthma, to: "0") }
        try toggle(asthma, to: "1")
        try savePreferences(in: app)

        try terminateIfRunning(app)
        app.launch()
        try openPreferences(in: app)
        try reveal(asthma, in: app)
        try requireValue("1", for: asthma, "The saved topic must be restored after relaunch.")

        try clearPreferences(in: app)
        try reveal(asthma, in: app, towardTop: true)
        try requireValue("0", for: asthma, "Clearing must switch off the saved topic.")

        try terminateIfRunning(app)
        app.launch()
        try openPreferences(in: app)
        try reveal(asthma, in: app)
        try requireValue("0", for: asthma, "Clearing must stay cleared after relaunch.")
    }

    @MainActor
    func testGuestSimpleTodayRemembersMealChoiceUntilUndo() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        let simpleToday = app.switches["starter-preferences-simple-today"].firstMatch
        let today = app.tabBars.buttons["Today"]
        let food = app.buttons["today-starter-food"]
        let pick = app.buttons["starter-food-pick"]
        let undo = app.buttons["starter-food-undo"]

        addTeardownBlock { @MainActor in
            try self.terminateIfRunning(app)
        }
        app.launch()
        try openPreferences(in: app)
        try clearPreferences(in: app)
        try reveal(simpleToday, in: app, towardTop: true)
        try requireValue("0", for: simpleToday, "Clearing must switch off Simple Today.")
        try toggle(simpleToday, to: "1")
        addTeardownBlock { @MainActor in
            if app.state != .runningForeground { app.activate() }
            try self.openPreferences(in: app)
            try self.clearPreferences(in: app)
            try self.tap(today)
            let meal = app.navigationBars["Your next meal"]
            if meal.exists { try self.tap(meal.buttons.firstMatch) }
            XCTAssertTrue(app.buttons["Strength toolkit"].waitForExistence(timeout: 5))
        }

        try savePreferences(in: app)

        try tap(today)
        try tap(food)
        try tap(pick)

        try tap(food)
        let chosen = app.staticTexts["You picked a meal for today."]
        _ = try XCTUnwrap(chosen.waitForExistence(timeout: 5) ? chosen : nil,
                          "The chosen meal must appear when the sheet reopens.")
        XCTAssertFalse(pick.exists)
        try tap(undo)

        try tap(food)
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.exists)
    }

    @MainActor
    func testClubReportedMinorLocksAgeChoiceInStarterPreferences() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 7, name: "Мартин Колев")

        try openPreferences(in: app)
        // The club notice renders beneath the disabled Age picker once the club response is applied.
        let notice = app.staticTexts["Your club says you are under 18, so this is set for you."]
        _ = try XCTUnwrap(notice.waitForExistence(timeout: 12) ? notice : nil,
                          "The club-reported minor must see the club age notice.")
        // The club-reported minor sees a fixed age row, not a picker; query the row by identifier.
        let age = app.descendants(matching: .any).matching(identifier: "starter-preferences-age").firstMatch
        XCTAssertTrue(age.waitForExistence(timeout: 5), "The age row must exist.")
        let shown = (age.label) + " " + ((age.value as? String) ?? "")
        XCTAssertTrue(shown.contains("Under 18"), "The age row must show the localized Under 18 choice.")
        XCTAssertFalse(shown.contains("prefs.age"), "The age row must not expose raw localization keys.")
        let agePicker = app.descendants(matching: .any).matching(identifier: "starter-preferences-age-picker").firstMatch
        XCTAssertFalse(agePicker.exists, "The club-reported minor must not get an age picker action.")
        let conditionNote = app.descendants(matching: .any).matching(identifier: "starter-preferences-condition-note").firstMatch
        XCTAssertFalse(conditionNote.exists, "The club-reported minor must not see condition matching.")
    }

    @MainActor
    func testVerifiedAdultSuggestionIsAppliedOnlyAfterConsentAndSurvivesRelaunch() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 1, name: "Александра Иванова")

        try openPreferences(in: app)
        // The club-verified adult athlete still needs an explicit adult age before matching is offered.
        let age = app.descendants(matching: .any).matching(identifier: "starter-preferences-age-picker").firstMatch
        try tap(age)
        let adult = app.buttons["18 to 64"].firstMatch.exists
            ? app.buttons["18 to 64"].firstMatch
            : app.staticTexts["18 to 64"].firstMatch
        try tap(adult)
        try savePreferences(in: app)

        let note = app.descendants(matching: .any).matching(identifier: "starter-preferences-condition-note").firstMatch
        let find = app.buttons["starter-preferences-condition-find"]
        let suggestion = app.switches["starter-preferences-condition-suggestion-celiac"].firstMatch
        let apply = app.buttons["starter-preferences-condition-apply"]
        let review = app.staticTexts["Select the topics that apply, then add them to your choices."]
        let added = app.staticTexts["Added to your choices. Tap Save to keep them."]
        let celiacTopic = app.switches["starter-preferences-topic-celiac"].firstMatch

        // The note and its topic list sit above Save, so after saving the form scrolls toward the top.
        try reveal(note, in: app, towardTop: true)
        try tap(note)
        note.typeText("Synthetic note: fixture reports a coeliac diagnosis.")
        try dismissKeyboard(in: app)
        try tap(find)

        // Cancelling consent must leave the note unsent and show no suggestions.
        let cancel = app.buttons["Cancel"].firstMatch
        try tap(cancel)
        XCTAssertFalse(suggestion.waitForExistence(timeout: 2), "Cancelled consent must not show suggestions.")
        XCTAssertFalse(review.exists, "Cancelled consent must not show the review prompt.")

        // Confirming the same note produces the known catalogue suggestion from the fixture.
        try tap(find)
        let send = app.buttons["Send note"].firstMatch
        try tap(send)
        XCTAssertTrue(suggestion.waitForExistence(timeout: 15), "The fixture suggestion must appear after consent.")
        try reveal(suggestion, in: app, centered: true)

        // Suggestions only change the unsaved draft until the user adds and saves them.
        try toggle(suggestion, to: "1")
        try tap(apply)
        try reveal(added, in: app)
        // The topic list sits above the Suggestions section, so the form scrolls toward the top.
        try reveal(celiacTopic, in: app, towardTop: true)
        try requireValue("1", for: celiacTopic, "The added suggestion must switch on the matching topic.")
        try savePreferences(in: app)

        try terminateIfRunning(app)
        app.launch()
        try openPreferences(in: app)
        // Settings open at the top of the form, and the saved topic sits below, so scroll down to it.
        try reveal(celiacTopic, in: app)
        try requireValue("1", for: celiacTopic, "The saved suggestion must be restored after relaunch.")
    }

    @MainActor
    private func dismissKeyboard(in app: XCUIApplication) throws {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        // Drag the form content down so the keyboard retracts interactively; no navigation bar tap.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        from.press(forDuration: 0.05, thenDragTo: to)
        _ = try XCTUnwrap(keyboard.waitForNonExistence(timeout: 5) ? true : nil,
                          "The keyboard must close before the consent action is tapped.")
    }

    @MainActor
    private func terminateIfRunning(_ app: XCUIApplication) throws {
        let state = app.state
        guard state != .notRunning, state != .unknown else { return }
        app.terminate()
        _ = try XCTUnwrap(app.wait(for: .notRunning, timeout: 10) ? app : nil,
                          "Talos must stop before the next launch.")
    }

    @MainActor
    private func openPreferences(in app: XCUIApplication) throws {
        let profile = app.tabBars.buttons["Profile"]
        if !profile.isSelected { try tap(profile) }
        let title = app.navigationBars["Get started"]
        if !title.exists {
            let entry = app.buttons["profile-starter-preferences"]
            try reveal(entry, in: app)
            entry.tap()
        }
        _ = try XCTUnwrap(title.waitForExistence(timeout: 8) ? title : nil, "Get started must open.")
    }

    @MainActor
    private func savePreferences(in app: XCUIApplication) throws {
        let save = app.buttons["starter-preferences-save"]
        try reveal(save, in: app)
        save.tap()
        try reveal(app.staticTexts["Saved on this phone."], in: app)
    }

    @MainActor
    private func clearPreferences(in app: XCUIApplication) throws {
        let clear = app.buttons["starter-preferences-clear"]
        try reveal(clear, in: app)
        clear.tap()
        let confirm = app.buttons["Clear"]
        try tap(confirm)
        _ = try XCTUnwrap(confirm.wait(for: \.exists, toEqual: false, timeout: 5) ? true : nil,
                          "The clear confirmation must close.")
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication,
                        towardTop: Bool = false, centered: Bool = false) throws {
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        // A row can report hittable while still overlapping the edge of the form.
        let viewport = app.frame
        let middle = viewport.insetBy(dx: 0, dy: viewport.height / 4)
        func isReachable() -> Bool {
            element.exists && element.isHittable && (!centered || middle.contains(element.frame))
        }
        for _ in 0..<6 {
            if isReachable() { return }
            let frame = centered && element.exists ? element.frame : .null
            let scrollUp = centered && !frame.isEmpty ? frame.midY < middle.midY : towardTop
            let start = scrollUp ? upper : lower
            let end = scrollUp ? lower : upper
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        _ = try XCTUnwrap(isReachable() ? element : nil, "Could not reach \(element).")
    }

    @MainActor
    private func tap(_ element: XCUIElement) throws {
        _ = try XCTUnwrap(element.wait(for: \.isHittable, toEqual: true, timeout: 8) ? element : nil,
                          "Could not tap \(element).")
        element.tap()
    }

    @MainActor
    private func toggle(_ control: XCUIElement, to value: String) throws {
        // SwiftUI can expose the whole Form row. Tap the switch at its trailing edge.
        control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -26, dy: 0)).tap()
        try requireValue(value, for: control, "The switch must change to \(value).")
    }

    @MainActor
    private func requireValue(_ value: String, for element: XCUIElement, _ message: String) throws {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        _ = try XCTUnwrap(XCTWaiter.wait(for: [expected], timeout: 5) == .completed ? true : nil, message)
    }
}
