import Foundation
import XCTest

final class AthleteFeedbackUITests: XCTestCase {
    @MainActor
    func testAthleteReplyAppearsInTheirThreadAfterRelaunch() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn()
        let link = try XCTUnwrap(URL(string: "talos://tool/feedback"))
        app.open(link)
        let draft = app.descendants(matching: .any)["athlete-feedback-draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        let reply = "Simulator reply " + UUID().uuidString.prefix(8)
        draft.tap()
        draft.typeText(String(reply))
        let send = app.buttons["athlete-feedback-send"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
        let posted = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", String(reply))).firstMatch
        XCTAssertTrue(posted.waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        app.open(link)
        XCTAssertTrue(posted.waitForExistence(timeout: 10))
    }
}
