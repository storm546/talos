import Foundation
import XCTest

final class AthleteRecordsUITests: XCTestCase {
    @MainActor
    func testAthleteRecordsAndTrainingLoadReadFromClub() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn()

        let training = app.tabBars.buttons["Training"]
        XCTAssertTrue(training.wait(for: \.isHittable, toEqual: true, timeout: 8))
        training.tap()
        let records = app.buttons["training-records-link"]
        XCTAssertTrue(records.wait(for: \.isHittable, toEqual: true, timeout: 8))
        records.tap()
        XCTAssertTrue(app.navigationBars["Records"].waitForExistence(timeout: 8))
        let best = app.descendants(matching: .any)["athlete-record-heaviest_set"].firstMatch
        XCTAssertTrue(best.waitForExistence(timeout: 12), "The seeded athlete has club strength records.")

        app.open(try XCTUnwrap(URL(string: "talos://tool/load")))
        XCTAssertTrue(app.navigationBars["Sessions and load"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["training-load-coverage"].waitForExistence(timeout: 12))
        app.open(try XCTUnwrap(URL(string: "talos://tool/records")))
        XCTAssertTrue(app.navigationBars["Records"].waitForExistence(timeout: 10))
        XCTAssertTrue(best.waitForExistence(timeout: 12))
    }
}
