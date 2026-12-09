import Foundation
import XCTest

final class TalosAuthenticatedUITests: XCTestCase {
    @MainActor
    func testAthleteSignInCheckInHealthAndSignOut() throws {
        guard let server = ProcessInfo.processInfo.environment["TALOS_TEST_SERVER_URL"] else {
            throw XCTSkip("Requires the disposable loopback TLS fixture used by the iOS simulator workflow.")
        }
        let url = try XCTUnwrap(URL(string: server))
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host(), "127.0.0.1")
        _ = try XCTUnwrap(url.port)
        guard url.scheme == "https", url.host() == "127.0.0.1" else { return }

        let app = XCUIApplication()
        // Prefill the same editable server preference as the normal UI. Use the actual credential fields to sign in.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en",
                               "-club.server", server]
        app.launch()
        defer { restoreGuest(app) }

        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        profile.tap()
        let signIn = app.buttons["Sign in"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 8))
        signIn.tap()

        let serverField = app.textFields["Club server URL"]
        XCTAssertTrue(serverField.waitForExistence(timeout: 8))
        XCTAssertEqual(serverField.value as? String, server)
        let email = app.textFields["Email"]
        email.tap()
        email.typeText("athlete1@demo.test")
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("demo1234\n")

        let today = app.tabBars.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: 15))
        today.tap()
        XCTAssertTrue(app.staticTexts["Readiness"].waitForExistence(timeout: 15))
        let checkIn = app.buttons.matching(NSPredicate(format: "label IN %@", ["Check in", "Edit check-in"])).firstMatch
        XCTAssertTrue(checkIn.waitForExistence(timeout: 10))
        checkIn.tap()
        XCTAssertTrue(app.navigationBars["Check in"].waitForExistence(timeout: 8))
        let sleep = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Sleep", "Sleep,")).firstMatch
        XCTAssertTrue(sleep.waitForExistence(timeout: 12), "Check-in must load athlete ratings from the HTTPS server")
        app.navigationBars.buttons.firstMatch.tap()

        profile.tap()
        XCTAssertTrue(app.staticTexts["Александра Иванова"].waitForExistence(timeout: 8))
        app.buttons["Apple Health"].tap()
        XCTAssertTrue(app.navigationBars["Apple Health"].waitForExistence(timeout: 8))
        let privacy = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "This preview stays on this device."))
            .firstMatch
        XCTAssertTrue(privacy.waitForExistence(timeout: 8))

        app.terminate()
        app.launch()
        profile.tap()
        XCTAssertTrue(app.staticTexts["Александра Иванова"].waitForExistence(timeout: 8),
                      "The signed-in session must survive an app relaunch")
        app.buttons["Sign out"].tap()
        profile.tap()
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Apple Health"].exists)

        app.terminate()
        app.launch()
        profile.tap()
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Александра Иванова"].exists)
        XCTAssertFalse(app.buttons["Apple Health"].exists)
    }

    @MainActor
    private func restoreGuest(_ app: XCUIApplication) {
        app.terminate()
        app.launch()
        let profile = app.tabBars.buttons["Profile"]
        if profile.waitForExistence(timeout: 5) {
            profile.tap()
            let signOut = app.buttons["Sign out"]
            if signOut.exists {
                signOut.tap()
                profile.tap()
                XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 5))
            }
        }
        app.terminate()
    }
}
