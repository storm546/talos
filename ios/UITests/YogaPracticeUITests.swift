import XCTest

final class YogaPracticeUITests: XCTestCase {
    @MainActor
    func testGuidedYogaWaitsForStartMovesBetweenPosesAndAsksHowItFelt() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language", "en"]
        app.launch()

        let training = app.tabBars.buttons["Move"]
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        tap(app.buttons["yoga-training-link"], in: app)
        if app.buttons["yoga-end"].exists { tap(app.buttons["yoga-end"], in: app) }

        tap(app.buttons["yoga-seated"], in: app)
        XCTAssertTrue(app.staticTexts["Tall sitting"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["yoga-pause"].staticTexts["Start"].waitForExistence(timeout: 5), "Yoga must wait for Start")
        tap(app.buttons["yoga-next"], in: app)
        XCTAssertTrue(app.staticTexts["Ease your shoulders"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-previous"], in: app)
        XCTAssertTrue(app.staticTexts["Tall sitting"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-end"], in: app)

        let chair = app.switches["yoga-chair-only"]
        setSwitch(chair, to: "1", in: app)
        tap(app.buttons["yoga-morning"], in: app)
        XCTAssertFalse(app.staticTexts["Cat and cow"].waitForExistence(timeout: 2), "Chair-only Morning still needs the floor")
        XCTAssertTrue(app.staticTexts["Seated cat and cow"].exists)
        tap(app.buttons["yoga-end"], in: app)
        setSwitch(chair, to: "0", in: app)

        tap(app.buttons["yoga-quiet"], in: app)
        for _ in 0..<4 {
            if app.staticTexts["Practice ended"].exists { break }
            tap(app.buttons["yoga-next"], in: app)
        }
        XCTAssertTrue(app.staticTexts["Practice ended"].waitForExistence(timeout: 5))
        tap(app.buttons["yoga-feel-right"], in: app)
        XCTAssertTrue(app.staticTexts["yoga-pace-note"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["yoga-seated"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func setSwitch(_ control: XCUIElement, to value: String, in app: XCUIApplication) {
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        for _ in 0..<4 where !control.isHittable { app.swipeUp() }
        if control.value as? String == value { return }
        // SwiftUI exposes the full row as a switch. Activate its trailing thumb.
        control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -26, dy: 0)).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 8), .completed, "The chair-only switch must keep the requested value")
    }

    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        for _ in 0..<4 {
            if element.isHittable {
                element.tap()
                return
            }
            app.swipeUp()
        }
        XCTFail("Could not reach \(element)")
    }
}
