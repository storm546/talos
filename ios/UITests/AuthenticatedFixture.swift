import Foundation
import XCTest

@MainActor
struct AuthenticatedFixture {
    let app: XCUIApplication
    private let server: String

    init() throws {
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
    }

    func signIn(athlete: Int = 1, name: String = "Александра Иванова") throws {
        let profile = app.tabBars.buttons["Profile"]
        _ = try XCTUnwrap(profile.wait(for: \.isHittable, toEqual: true, timeout: 10) ? profile : nil)
        profile.tap()
        let signIn = app.buttons["Sign in"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 8))
        signIn.tap()

        let serverField = app.textFields["Club server URL"]
        XCTAssertTrue(serverField.waitForExistence(timeout: 8))
        let configuredServer = serverField.value as? String
        _ = try XCTUnwrap(configuredServer == server ? configuredServer : nil,
                          "Credentials must go to the disposable fixture.")
        let email = app.textFields["Email"]
        email.tap()
        email.typeText("athlete\(athlete)@demo.test")
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("demo1234\n")

        XCTAssertTrue(password.waitForNonExistence(timeout: 15))
        _ = try XCTUnwrap(profile.wait(for: \.isHittable, toEqual: true, timeout: 10) ? profile : nil,
                          "Profile must remain hittable after sign-in in the same app session.")
        profile.tap()
        let athleteName = app.staticTexts[name]
        _ = try XCTUnwrap(athleteName.waitForExistence(timeout: 8) ? athleteName : nil,
                          "The fixture athlete must be signed in before continuing.")
    }

    func restoreGuest() {
        defer { app.terminate() }
        let cancelSignIn = app.navigationBars["Sign in"].buttons["Cancel"]
        if cancelSignIn.isHittable { cancelSignIn.tap() }
        let profile = app.tabBars.buttons["Profile"]
        guard profile.wait(for: \.isHittable, toEqual: true, timeout: 5) else {
            XCTFail("Profile must open to restore the fixture's guest state.")
            return
        }
        profile.tap()
        let profileBar = app.navigationBars["Profile"]
        for _ in 0..<4 where !profileBar.exists {
            let back = app.navigationBars.firstMatch.buttons.firstMatch
            guard back.isHittable else { break }
            back.tap()
        }
        let signOut = app.buttons["Sign out"]
        if signOut.exists {
            signOut.tap()
            XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 5))
            profile.tap()
        }
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 5))
    }
}
