import Foundation
import XCTest

final class NutritionPlanUITests: XCTestCase {
    @MainActor
    func testAthleteSavesMaintainGoalAndRefetchesNutritionPlan() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn()

        let food = app.tabBars.buttons["Food"]
        food.tap()
        let link = app.buttons["nutrition-plan-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        if !link.isHittable { app.swipeUp() }
        link.tap()
        let edit = app.buttons["nutrition-plan-edit-goal"]
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        XCTAssertEqual(edit.label, "Set a goal")
        edit.tap()
        let protein = app.textFields["nutrition-goal-protein"]
        XCTAssertTrue(protein.waitForExistence(timeout: 8))
        XCTAssertEqual(protein.value as? String, "130")
        XCTAssertFalse(app.textFields["nutrition-goal-weight"].exists)
        app.buttons["nutrition-plan-save-goal"].tap()
        XCTAssertTrue(app.staticTexts["Nutrition goal saved."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Maintain weight"].waitForExistence(timeout: 12))

        app.terminate()
        app.launch()
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        food.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        if !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        XCTAssertEqual(edit.label, "Change goal")
    }
}
