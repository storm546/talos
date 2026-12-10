import Foundation
import XCTest

final class NutritionPlanUITests: XCTestCase {
    @MainActor
    func testAthleteSavesMaintainGoalAndRefetchesNutritionPlan() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn()

        let food = app.tabBars.buttons["Food"]
        food.tap()
        let link = app.buttons["nutrition-plan-link"]
        let edit = app.buttons["nutrition-plan-edit-goal"]
        let plan = app.navigationBars["Nutrition plan"]
        let loadFailure = app.staticTexts["Could not load your club’s nutrition plan."]

        func openPlan() throws {
            try app.revealNutritionControl(link)
            link.tap()
            _ = try XCTUnwrap(plan.waitForExistence(timeout: 8) ? plan : nil)
            let loaded = edit.waitForExistence(timeout: 12)
            _ = try XCTUnwrap(loaded ? edit : nil,
                              loadFailure.exists ? loadFailure.label : "The loaded plan must offer a goal action.")
            try app.revealNutritionControl(edit)
        }

        try openPlan()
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
        try openPlan()
        XCTAssertEqual(edit.label, "Change goal")
    }
}
