import Foundation
import XCTest

final class ClubAssistantUITests: XCTestCase {
    @MainActor
    func testAthleteReviewsAndConfirmsAssistantProposal() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn(athlete: 6, name: "Елена Димитрова")

        app.open(try XCTUnwrap(URL(string: "talos://tool/assistant")))
        let message = app.descendants(matching: .any)["assistant-message"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        message.tap()
        message.typeText("Save 73.2 kg today.")
        let send = app.buttons["assistant-send"]
        XCTAssertTrue(send.waitForExistence(timeout: 8))
        send.tap()

        let confirm = app.buttons["assistant-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["assistant-discard"].exists)
        let summary = app.staticTexts["assistant-action-summary"].firstMatch
        XCTAssertTrue(summary.exists)
        XCTAssertTrue(summary.label.contains("73.2"), "The proposed weight must be readable before confirmation.")
        confirm.tap()
        let receipt = app.staticTexts["assistant-notice"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 15))
        XCTAssertEqual(receipt.label, "Changes saved: 1.")
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))

        app.open(try XCTUnwrap(URL(string: "talos://tool/weight")))
        let weight = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "73.2")).firstMatch
        XCTAssertTrue(weight.waitForExistence(timeout: 15), "Weight history must show the confirmed change.")
    }
}
