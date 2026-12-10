import CoreGraphics
import Foundation
import XCTest

@MainActor
struct AuthenticatedFixture {
    let app: XCUIApplication
    private let server: String

    init(_ test: XCTestCase) throws {
        guard let server = ProcessInfo.processInfo.environment["TALOS_TEST_SERVER_URL"] else {
            throw XCTSkip("Requires the disposable loopback TLS fixture used by the iOS simulator workflow.")
        }
        let url = try XCTUnwrap(URL(string: server))
        let isFixture = url.scheme == "https" && url.host() == "127.0.0.1" && url.port != nil
        _ = try XCTUnwrap(isFixture ? url : nil, "Use the disposable HTTPS loopback fixture.")
        self.server = server
        app = XCUIApplication()
        // Prefill the same editable server preference as the normal UI.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en",
                               "-club.server", server]
        test.addUIInterruptionMonitor(withDescription: "iOS password save prompt") { interruption in
            let notNow = interruption.buttons["Not Now"]
            guard notNow.exists else { return false }
            notNow.tap()
            return true
        }
        test.addTeardownBlock { [app] in
            try await Self.cleanUp(app)
        }
    }

    func signIn(athlete: Int = 1, name: String = "Александра Иванова") throws {
        let profile = app.tabBars.buttons["Profile"]
        try ensureGuest()
        try tap(app.buttons["Sign in"].firstMatch)
        try submitSignIn(athlete: athlete)

        // The password prompt can appear after the sign-in sheet closes.
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while !profile.isHittable {
            _ = try XCTUnwrap(ProcessInfo.processInfo.systemUptime < deadline ? true : nil,
                              "Profile must remain hittable after sign-in in the same app session.")
            try Self.dismissPasswordPrompt(in: app, timeout: 1)
        }
        try Self.openProfile(app)
        let athleteName = app.staticTexts[name]
        _ = try XCTUnwrap(athleteName.waitForExistence(timeout: 8) ? athleteName : nil,
                          "The fixture athlete must be signed in before continuing.")
    }

    func submitSignIn(athlete: Int) throws {
        let serverField = app.textFields["Club server URL"]
        _ = try XCTUnwrap(serverField.waitForExistence(timeout: 10) ? serverField : nil)
        let configuredServer = serverField.value as? String
        _ = try XCTUnwrap(configuredServer == server ? configuredServer : nil,
                          "Credentials must go to the disposable fixture.")
        let email = app.textFields["Email"]
        let keyboard = app.keyboards.firstMatch
        try tap(email)
        if !keyboard.waitForExistence(timeout: 4) {
            try Self.dismissPasswordPrompt(in: app, timeout: 1)
            try tap(email)
            _ = try XCTUnwrap(keyboard.waitForExistence(timeout: 4) ? keyboard : nil,
                              "The keyboard must be ready before entering the fixture email.")
        }
        let address = "athlete\(athlete)@demo.test"
        email.typeText(address)
        if email.value as? String != address {
            email.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            let entered = email.value as? String ?? ""
            let count = entered == email.placeholderValue ? 0 : entered.count
            email.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + address)
        }
        let entered = email.value as? String
        _ = try XCTUnwrap(entered == address ? email : nil,
                          "Expected fixture email \(address), found \(entered ?? "no value").")
        let password = app.secureTextFields["Password"]
        try tap(password)
        password.typeText("demo1234")

        let submit = app.buttons["sign-in-submit"]
        _ = try XCTUnwrap(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8) ? submit : nil,
                          "The sign-in form must accept the fixture credentials.")
        // The keyboard is up while the password field has focus, and it can cover the form button.
        // Submit through the same secure field's Go/Return action, which runs the field's onSubmit.
        password.typeText("\n")

        let signInScreen = app.navigationBars["Sign in"]
        // A single resubmit covers the transient connection failure the club can report on the first attempt.
        // Credential errors and any other status text are not retried.
        let transientFailure = app.staticTexts["Sign-in failed. Check your connection and server address."]
        var retriedTransientFailure = false
        // ClubAPI allows 30 seconds for the request. Leave time for the simulator
        // to report the result and dismiss any password prompt.
        let attemptTimeout: TimeInterval = 45
        var deadline = ProcessInfo.processInfo.systemUptime + attemptTimeout
        repeat {
            try Self.dismissPasswordPrompt(in: app)
            if signInScreen.waitForNonExistence(timeout: 1) {
                try Self.dismissPasswordPrompt(in: app)
                return
            }
            // The server URL was verified before the first submit and is never edited, so the resubmit does not
            // re-read that field. Once the sheet has closed, the field is gone and reading it fails the test.
            // Wait for the failure text and button: single snapshot checks can miss a state that is still settling.
            if !retriedTransientFailure, signInScreen.exists, transientFailure.waitForExistence(timeout: 1),
               submit.exists, submit.isEnabled {
                retriedTransientFailure = true
                if !submit.isHittable { app.swipeUp() }
                try tap(submit)
                deadline = ProcessInfo.processInfo.systemUptime + attemptTimeout
            }
        } while ProcessInfo.processInfo.systemUptime < deadline
        _ = try XCTUnwrap(signInScreen.exists ? nil : true,
                          "The sign-in screen must close after the club accepts the credentials. "
                          + "retried=\(retriedTransientFailure), failureText=\(transientFailure.exists), "
                          + "submitEnabled=\(submit.exists && submit.isEnabled)")
    }

    func ensureGuest() throws {
        try Self.restoreGuest(app)
    }

    func tap(_ element: XCUIElement) throws {
        _ = try XCTUnwrap(try waitUntilHittable(element) ? element : nil,
                          "Expected a tappable control matching \(element).")
        element.tap()
    }

    func waitUntilHittable(_ element: XCUIElement) throws -> Bool {
        if element.wait(for: \.isHittable, toEqual: true, timeout: 8) { return true }
        let dismissed = try Self.dismissPasswordPrompt(in: app, timeout: 1)
        return dismissed && element.wait(for: \.isHittable, toEqual: true, timeout: 5)
    }

    private static func cleanUp(_ app: XCUIApplication) throws {
        if app.state == .notRunning { app.launch() }
        try dismissPasswordPrompt(in: app, timeout: 1)
        // Opening Today also dismisses a pending sign-in sheet.
        app.open(try XCTUnwrap(URL(string: "talos://tool/today")))
        let today = app.navigationBars["Today"]
        _ = try XCTUnwrap(today.waitForExistence(timeout: 5) ? today : nil,
                          "The Today root must be visible before fixture sign-out.")
        try restoreGuest(app)
    }

    private static func restoreGuest(_ app: XCUIApplication) throws {
        try openProfile(app)
        let signOut = app.buttons["Sign out"]
        if signOut.exists {
            signOut.tap()
            try openProfile(app)
        }
        let signIn = app.buttons["Sign in"].firstMatch
        _ = try XCTUnwrap(signIn.waitForExistence(timeout: 5) ? signIn : nil, "The fixture must return to guest mode.")
    }

    private static func openProfile(_ app: XCUIApplication) throws {
        let profile = app.tabBars.buttons["Profile"]
        _ = try XCTUnwrap(profile.wait(for: \.isHittable, toEqual: true, timeout: 10) ? profile : nil,
                          "Profile must be tappable.")
        profile.tap()
        let root = app.navigationBars["Profile"]
        if root.waitForExistence(timeout: 5) { return }
        if !profile.isSelected {
            try dismissPasswordPrompt(in: app)
            profile.tap()
        }
        // Today resets its own stack. Profile can still have destinations pushed.
        for _ in 0..<3 {
            if root.waitForExistence(timeout: 5) { return }
            let back = app.navigationBars.firstMatch.buttons.firstMatch
            _ = try XCTUnwrap(back.wait(for: \.isHittable, toEqual: true, timeout: 5) ? back : nil,
                              "Profile must have a back button when a destination is open.")
            back.tap()
        }
        _ = try XCTUnwrap(root.waitForExistence(timeout: 5) ? root : nil, "The Profile root must be visible.")
    }

    @discardableResult
    private static func dismissPasswordPrompt(in app: XCUIApplication, timeout: TimeInterval = 2) throws -> Bool {
        let notNow = app.sheets["Save Password?"].buttons["Not Now"].firstMatch
        guard notNow.waitForExistence(timeout: timeout) else { return false }
        notNow.tap()
        _ = try XCTUnwrap(notNow.waitForNonExistence(timeout: 12) ? true : nil,
                          "The iOS password prompt must close before interacting with Talos.")
        return true
    }
}
