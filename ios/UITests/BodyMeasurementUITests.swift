import CoreGraphics
import Foundation
import XCTest

final class BodyMeasurementUITests: XCTestCase {
    @MainActor
    func testAthleteSavesManualTapeMeasurementAndRefetchesHistory() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        let link = app.buttons["profile-body-measurements"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()
        XCTAssertTrue(app.staticTexts["No body measurements yet."].waitForExistence(timeout: 12))
        app.buttons["body-measurement-add"].tap()
        let waist = app.textFields["body-measurement-waist_cm"]
        XCTAssertTrue(waist.waitForExistence(timeout: 8))
        XCTAssertFalse(app.textFields["Height (cm)"].exists)
        waist.tap()
        waist.typeText("84.6")
        let save = app.buttons["body-measurement-save"]
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.56))
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.26))
        for _ in 0..<4 {
            if save.exists && save.isHittable { break }
            middle.press(forDuration: 0.05, thenDragTo: top)
        }
        XCTAssertTrue(save.isHittable)
        save.tap()
        XCTAssertTrue(app.staticTexts["Measurement saved to your club."].waitForExistence(timeout: 12))

        let value = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "84.6 cm")).firstMatch
        XCTAssertTrue(value.waitForExistence(timeout: 12), "The saved measurement must come back in the club response.")
        app.terminate()
        app.launch()
        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()
        XCTAssertTrue(value.waitForExistence(timeout: 12), "Relaunch must fetch the club’s tape measurement again.")
        XCTAssertFalse(app.staticTexts["Body fat estimate"].exists)
    }
}
