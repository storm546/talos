import XCTest

final class ExerciseGuideUITests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()
        addTeardownBlock { @MainActor in
            let state = app.state
            guard state != .notRunning, state != .unknown else { return }
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "Talos must stop before the next test.")
        }

        return app
    }

    @MainActor
    func testGuestFindsBackSquatAndOpensItsSteps() {
        let app = launch()
        let training = app.tabBars.buttons["Move"]
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        let link = app.buttons["training-guide-library-link"]
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()

        let picker = app.buttons["exercise-guide-equipment"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.tap()
        app.buttons["Any equipment"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Back squat")

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Back squat")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.navigationBars["Back squat"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["How to do it"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "1. ")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testGuestSavesKitOnTodayAndOpensMatchingGuide() {
        let app = launch()
        func reveal(_ element: XCUIElement) {
            for _ in 0..<12 where !element.isHittable { app.swipeUp() }
            XCTAssertTrue(element.isHittable)
        }
        let equipment = app.buttons["everyday-equipment"]
        reveal(equipment)
        equipment.tap()
        let rack = app.switches["Rack with safeties"]
        reveal(rack)
        if rack.value as? String == "1" { rack.tap() }
        let save = app.buttons["Save my equipment"]
        reveal(save)
        save.tap()
        let browse = app.buttons["gym-browse-matches"]
        reveal(browse)
        browse.tap()
        XCTAssertTrue(app.buttons["exercise-guide-my-equipment"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Back squat")
        let noMatches = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No matches")).firstMatch
        XCTAssertTrue(noMatches.waitForExistence(timeout: 5))
        search.buttons.firstMatch.tap()
        search.typeText("Push-up")
        let pushUp = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Push-up")).firstMatch
        XCTAssertTrue(pushUp.waitForExistence(timeout: 5))
        pushUp.tap()
        XCTAssertTrue(app.staticTexts["How to do it"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Move"].tap()
        let library = app.buttons["training-guide-library-link"]
        reveal(library)
        library.tap()
        XCTAssertTrue(app.buttons["exercise-guide-my-equipment"].waitForExistence(timeout: 5))
    }
}
