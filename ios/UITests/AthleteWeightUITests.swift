import Foundation
import XCTest

final class AthleteWeightUITests: XCTestCase {
    @MainActor
    func testAthleteLogsWeightAndRefetchesDiary() throws {
        executionTimeAllowance = 300
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        let link = app.buttons["profile-athlete-weight"]
        guard require(link, "profile-athlete-weight", in: app) else { return }
        link.tap()

        let addWeight = app.buttons["athlete-weight-add"]
        guard require(addWeight, "athlete-weight-add", in: app) else { return }
        addWeight.tap()

        let field = app.textFields["athlete-weight-kg"]
        guard require(field, "athlete-weight-kg", in: app) else { return }
        let editorBar = app.navigationBars["Log weigh-in"]
        guard require(editorBar, "weigh-in-editor-title", in: app, hittable: false) else { return }
        field.tap()
        field.typeText("87.3")
        let save = app.buttons["athlete-weight-save"]
        guard require(save, "athlete-weight-save", in: app) else { return }
        save.tap()
        let receipt = app.alerts["Weigh-in saved"]
        guard require(receipt, "weigh-in-receipt", in: app, hittable: false) else { return }
        receipt.buttons["Done"].tap()

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "87.3 kg")).firstMatch
        for _ in 0..<4 {
            if row.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 12), "The saved weigh-in must come back in the club response.")
        app.terminate()
        app.launch()
        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()
        guard require(link, "profile-athlete-weight-after-relaunch", in: app) else { return }
        link.tap()
        XCTAssertTrue(app.staticTexts["Latest trend"].exists || app.staticTexts["Weight trend (kg)"].waitForExistence(timeout: 12))
        for _ in 0..<4 {
            if row.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 12), "The existing club weight must appear after relaunch.")
    }

    /// Waits once for the element and fails with a screenshot and accessibility hierarchy attached.
    /// No retry or scroll loop: a missing or unhittable element is reported at the step that failed.
    @MainActor
    private func require(_ element: XCUIElement, _ step: String, in app: XCUIApplication, hittable: Bool = true) -> Bool {
        let ready = element.waitForExistence(timeout: 8) && (!hittable || element.isHittable)
        guard !ready else { return true }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "\(step)-screenshot"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "\(step)-hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        XCTFail("\(step) was not \(hittable ? "hittable" : "visible") in the weigh-in flow; see attached screenshot and hierarchy.")
        return false
    }
}
