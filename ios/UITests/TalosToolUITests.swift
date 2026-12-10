import Foundation
import XCTest

final class TalosToolUITests: XCTestCase {
    @MainActor
    func testGuestOpensPhoneDiagnostics() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()

        app.open(try XCTUnwrap(URL(string: "talos://tool/diagnostics")))
        XCTAssertTrue(app.navigationBars["Phone diagnostics"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["diagnostics-progress"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Jump 1 · Front · 30 fps"].exists)
    }

    @MainActor
    func testAthleteOpensActiveClubTestAndSeesCancelledSession() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 5, name: "Даниел Стоянов")

        app.open(try XCTUnwrap(URL(string: "talos://tool/sessions")))
        let session = app.buttons["club-test-session"].firstMatch
        _ = try XCTUnwrap(session.wait(for: \.isHittable, toEqual: true, timeout: 12) ? session : nil)
        XCTAssertEqual(app.buttons.matching(identifier: "club-test-session").count, 1)
        let cancelled = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Cancelled")).firstMatch
        XCTAssertTrue(cancelled.exists)
        session.tap()
        XCTAssertTrue(app.navigationBars["Analyze jump video"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Контролен тест на скоковете"].exists)
        XCTAssertFalse(app.buttons["Jump test"].exists)
    }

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
        app.open(try XCTUnwrap(URL(string: "talos://tool/rom")))
        XCTAssertTrue(app.navigationBars["Range of motion"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["field-joint"].firstMatch.exists)
        XCTAssertTrue(app.tabBars.buttons["Move"].isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["recorded-form-link"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["training-technique-link"].waitForExistence(timeout: 8))
        app.open(try XCTUnwrap(URL(string: "talos://tool/technique")))
        XCTAssertTrue(app.navigationBars["Technique"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Move"].isSelected)
        app.open(try XCTUnwrap(URL(string: "talos://tool/balance")))
        XCTAssertTrue(app.navigationBars["Single-leg balance"].waitForExistence(timeout: 10))
        app.open(try XCTUnwrap(URL(string: "talos://tool/speed")))
        XCTAssertTrue(app.navigationBars["Speed and reaction"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["speed-sprint-distance"].waitForExistence(timeout: 8))
        app.open(try XCTUnwrap(URL(string: "talos://tool/no-such-tool")))
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
    }

    @MainActor
    func testCheckInURLContinuesAfterSignIn() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()

        let link = try XCTUnwrap(URL(string: "talos://tool/checkin"))
        try fixture.ensureGuest()
        app.open(link)
        let server = app.textFields["Club server URL"]
        try fixture.submitSignIn(athlete: 1)

        let checkIn = app.navigationBars["Check in"]
        XCTAssertTrue(checkIn.waitForExistence(timeout: 15))
        let rating = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "Sleep", "Sleep,")).firstMatch
        XCTAssertTrue(rating.waitForExistence(timeout: 12))
        app.open(try XCTUnwrap(URL(string: "talos://tool/technique")))
        XCTAssertTrue(app.tabBars.buttons["Technique"].wait(for: \.isSelected, toEqual: true, timeout: 10))
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Today", "Move", "Food", "Technique", "Profile"])

        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.wait(for: \.isHittable, toEqual: true, timeout: 10))
        profile.tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 10))
        let signOut = app.buttons["Sign out"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10))
        signOut.tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.buttons["Technique"].exists)

        app.open(link)
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        XCTAssertFalse(checkIn.exists)
    }
}
