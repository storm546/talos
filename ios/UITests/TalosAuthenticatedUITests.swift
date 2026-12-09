import CoreGraphics
import Foundation
import XCTest

final class TalosAuthenticatedUITests: XCTestCase {
    @MainActor
    func testAthleteReviewsAndCopiesRecentMeal() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
        try fixture.signIn(athlete: 6, name: "Елена Димитрова")

        app.tabBars.buttons["Food"].tap()
        let repeatMeal = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "nutrition-repeat-")).firstMatch
        _ = try XCTUnwrap(repeatMeal.wait(for: \.isHittable, toEqual: true, timeout: 15) ? repeatMeal : nil)
        repeatMeal.tap()
        let confirm = app.buttons["nutrition-confirm-repeat"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Copy from ")).firstMatch.exists)
        app.navigationBars.firstMatch.buttons["Cancel"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Meal copied."].exists)

        repeatMeal.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Meal copied."].waitForExistence(timeout: 15))
    }

    @MainActor
    func testAthleteSignInCheckInHealthAndSignOut() throws {
        let fixture = try AuthenticatedFixture(self)
        let app = fixture.app
        app.launch()
        defer { fixture.restoreGuest() }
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
        defer { fixture.restoreGuest() }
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
        let save = app.buttons["Save to diary"]
        try reveal(save, in: app)
        save.tap()

        let deleteRow = app.buttons.matching(NSPredicate(format: "label == %@", "Delete \(name)")).firstMatch
        XCTAssertTrue(app.navigationBars["Log food"].waitForNonExistence(timeout: 15))
        let totals = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Logged totals")).firstMatch
        XCTAssertTrue(totals.waitForExistence(timeout: 12))
        try reveal(deleteRow, in: app)
        let savedIdentifier = deleteRow.identifier

        app.terminate()
        app.launch()
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        food.tap()
        XCTAssertTrue(totals.waitForExistence(timeout: 12), "Fetch the diary again after relaunch.")
        try reveal(deleteRow, in: app)
        XCTAssertEqual(deleteRow.identifier, savedIdentifier)
        deleteRow.tap()

        let confirmation = app.alerts["Delete diary entry?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8))
        let message = confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                                   name, "237 kcal")).firstMatch
        XCTAssertTrue(message.exists)
        confirmation.buttons["Delete entry"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 8))
        app.swipeDown()
        XCTAssertTrue(app.staticTexts["Diary entry deleted."].waitForExistence(timeout: 12))
        XCTAssertTrue(emptyDiary.waitForExistence(timeout: 12), "The refreshed diary must be empty after deletion.")
        XCTAssertFalse(deleteRow.exists)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath,
                        line: UInt = #line) throws {
        // Start above the decimal keypad when the quick add form is open.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.58))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
        for _ in 0..<4 {
            if element.exists && element.isHittable { return }
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        _ = try XCTUnwrap(element.exists && element.isHittable ? element : nil,
                          "Could not reach \(element)", file: file, line: line)
    }
}
