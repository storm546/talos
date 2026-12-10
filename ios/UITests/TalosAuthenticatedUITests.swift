import CoreGraphics
import Foundation
import XCTest

final class TalosAuthenticatedUITests: XCTestCase {
    @MainActor
    func testAthleteReviewsAndCopiesRecentMeal() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn(athlete: 6, name: "Елена Димитрова")

        app.tabBars.buttons["Food"].tap()
        let recentMeal = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "nutrition-repeat-")).firstMatch
        try app.revealNutritionControl(recentMeal, timeout: 15)
        let repeatMeal = app.buttons[recentMeal.identifier]
        repeatMeal.tap()
        let confirm = app.buttons["nutrition-confirm-repeat"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Copy from ")).firstMatch.exists)
        app.navigationBars.firstMatch.buttons["Cancel"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Meal copied."].exists)

        try app.revealNutritionControl(repeatMeal)
        repeatMeal.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        try app.revealNutritionControl(app.staticTexts["Meal copied."], timeout: 15) { app.swipeDown(velocity: .slow) }
    }

    @MainActor
    func testAthleteSignInCheckInHealthAndSignOut() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        try fixture.signIn()

        let profile = app.tabBars.buttons["Profile"]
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
    func testAthleteQuickFoodPersistsAfterRelaunchAndCanBeDeleted() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        // This fixture athlete has no seeded diary entries.
        try fixture.signIn(athlete: 3, name: "Иван Николов")

        let food = app.tabBars.buttons["Food"]
        food.tap()
        let emptyDiary = app.staticTexts["No food logged for this day."]
        XCTAssertTrue(emptyDiary.waitForExistence(timeout: 12))

        let name = "Fixture food \(UUID().uuidString.prefix(8).lowercased())"
        app.buttons["Log food"].firstMatch.tap()
        let quickAdd = app.buttons["Quick add"]
        XCTAssertTrue(quickAdd.waitForExistence(timeout: 8))
        quickAdd.tap()
        let foodLabel = app.textFields["Food label (optional)"]
        XCTAssertTrue(foodLabel.waitForExistence(timeout: 8))
        foodLabel.tap()
        foodLabel.typeText(name)
        let energy = app.textFields["Energy"]
        energy.tap()
        energy.typeText("237")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            // Scroll the form above the keypad to clear the keyboard toolbar from the save row.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.58))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = try XCTUnwrap(keyboard.waitForNonExistence(timeout: 8) ? true : nil,
                              "The keyboard must clear the save row before tapping Save to diary.")
        }
        let save = app.buttons["Save to diary"]
        try app.revealNutritionControl(save)
        save.tap()

        let deleteRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                         "nutrition-delete-", name)).firstMatch
        let foodSheet = app.navigationBars.matching(NSPredicate(format: "identifier IN %@", ["Quick add", "Log food"]))
            .firstMatch
        _ = try XCTUnwrap(foodSheet.waitForNonExistence(timeout: 15) ? true : nil,
                          "Saving must close the food logging sheet.")
        let totals = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Logged totals")).firstMatch
        XCTAssertTrue(totals.waitForExistence(timeout: 12))
        try app.revealNutritionControl(deleteRow)
        let savedIdentifier = deleteRow.identifier

        app.terminate()
        app.launch()
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        food.tap()
        XCTAssertTrue(totals.waitForExistence(timeout: 12), "Fetch the diary again after relaunch.")
        try app.revealNutritionControl(deleteRow)
        XCTAssertEqual(deleteRow.identifier, savedIdentifier)
        deleteRow.tap()

        let confirmation = app.alerts["Delete diary entry?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8))
        let message = confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                                   name, "237 kcal")).firstMatch
        XCTAssertTrue(message.exists)
        confirmation.buttons["Delete entry"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 8))
        try app.revealNutritionControl(app.staticTexts["Diary entry deleted."], timeout: 12) { app.swipeDown(velocity: .slow) }
        try app.revealNutritionControl(emptyDiary, timeout: 12)
        XCTAssertFalse(deleteRow.exists)
    }
}

extension XCUIApplication {
    @MainActor
    func revealNutritionControl(_ element: XCUIElement, timeout: TimeInterval = 8,
                                file: StaticString = #filePath, line: UInt = #line,
                                scroll: (() -> Void)? = nil) throws {
        let reveal = scroll ?? { self.swipeUp(velocity: .slow) }
        for _ in 0..<4 {
            if element.exists && element.isHittable { return }
            reveal()
        }
        _ = try XCTUnwrap(element.wait(for: \.isHittable, toEqual: true, timeout: timeout) ? element : nil,
                          "Could not reach \(element)", file: file, line: line)
    }
}
