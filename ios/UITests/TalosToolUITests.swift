import Foundation
import XCTest

final class TalosToolUITests: XCTestCase {
    @MainActor
    func testOpenURLSwitchesTabsAndUnknownToolReturnsToToday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        defer { app.terminate() }

        app.open(try XCTUnwrap(URL(string: "talos://tool/calculators")))
        XCTAssertTrue(app.navigationBars["Calculators"].waitForExistence(timeout: 10))
        app.open(try XCTUnwrap(URL(string: "talos://tool/timer")))
        XCTAssertTrue(app.navigationBars["Interval timer"].waitForExistence(timeout: 10))
        app.open(try XCTUnwrap(URL(string: "talos://tool/no-such-tool")))
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
    }

    @MainActor
    func testCheckInURLContinuesAfterSignIn() throws {
        let fixture = try AuthenticatedFixture()
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }

        let link = try XCTUnwrap(URL(string: "talos://tool/checkin"))
        app.open(link)
        let server = app.textFields["Club server URL"]
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        let expected = try XCTUnwrap(ProcessInfo.processInfo.environment["TALOS_TEST_SERVER_URL"])
        _ = try XCTUnwrap(server.value as? String == expected ? expected : nil)
        let email = app.textFields["Email"]
        email.tap()
        email.typeText("athlete1@demo.test")
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("demo1234\n")

        let checkIn = app.navigationBars["Check in"]
        XCTAssertTrue(checkIn.waitForExistence(timeout: 15))
        let rating = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Sleep", "Sleep,")).firstMatch
        XCTAssertTrue(rating.waitForExistence(timeout: 12))

        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 10))
        profile.tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 10))
        let signOut = app.buttons["Sign out"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10))
        signOut.tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))

        app.open(link)
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        XCTAssertFalse(checkIn.exists)
    }
}
