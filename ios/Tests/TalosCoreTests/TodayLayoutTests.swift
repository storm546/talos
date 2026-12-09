import Foundation
import XCTest
@testable import TalosCore

final class TodayLayoutTests: XCTestCase {
    private func decode(_ json: String) throws -> TodayLayout {
        try JSONDecoder().decode(TodayLayout.self, from: Data(json.utf8))
    }

    func testDefaultsMatchAndroidOrderAndRawValues() {
        let layout = TodayLayout()
        XCTAssertEqual(layout.ordered.map(\.rawValue), [
            "readiness", "plan", "checkin", "sleep", "nutrition", "training", "weight", "steps",
            "body", "form", "week", "records", "next_session", "messages"])
        XCTAssertTrue(layout.hidden.isEmpty)
        XCTAssertEqual(layout.visible, layout.ordered)
    }

    func testRoundTrip() throws {
        var layout = TodayLayout()
        layout.setHidden(true, card: .sleep)
        layout.move(IndexSet(integer: 0), to: 3)
        let data = try JSONEncoder().encode(layout)
        XCTAssertEqual(try JSONDecoder().decode(TodayLayout.self, from: data), layout)
    }

    func testOldAndUnknownDataDecodesWithoutDuplicates() throws {
        let layout = try decode(#"{"ordered":["steps","bogus","steps",7,"readiness"],"hidden":["sleep","sleep","nope"]}"#)
        XCTAssertEqual(layout.ordered.prefix(2), [.steps, .readiness])
        XCTAssertEqual(layout.ordered.count, TodayCard.allCases.count)
        XCTAssertEqual(Set(layout.ordered).count, TodayCard.allCases.count)
        XCTAssertEqual(layout.hidden, [.sleep])
    }

    func testMissingOrMalformedFieldsFallBackToDefaults() throws {
        XCTAssertEqual(try decode("{}"), TodayLayout())
        XCTAssertEqual(try decode(#"{"ordered":"x","hidden":3}"#), TodayLayout())
        XCTAssertEqual(try decode("[]"), TodayLayout())
    }

    func testHideAndShow() {
        var layout = TodayLayout()
        layout.setHidden(true, card: .plan)
        XCTAssertFalse(layout.visible.contains(.plan))
        XCTAssertTrue(layout.ordered.contains(.plan))
        layout.setHidden(false, card: .plan)
        XCTAssertEqual(layout, TodayLayout())
    }

    func testMoveUsesVisibleIndicesAndKeepsHiddenSlots() {
        var layout = TodayLayout()
        layout.setHidden(true, card: .plan)
        layout.move(IndexSet(integer: 0), to: 3) // readiness after sleep: visible index 3 is before nutrition
        XCTAssertEqual(layout.visible.prefix(4), [.checkIn, .sleep, .readiness, .nutrition])
        XCTAssertEqual(layout.ordered[1], .plan)
        XCTAssertEqual(Set(layout.ordered).count, TodayCard.allCases.count)
    }

    func testMoveDownToEndAndInvalidInput() {
        var layout = TodayLayout()
        layout.move(IndexSet(integer: 3), to: 0)
        XCTAssertEqual(layout.ordered.first, .sleep)
        let before = layout
        layout.move(IndexSet(integer: 99), to: 0)
        XCTAssertEqual(layout, before)
        layout.move(IndexSet(integer: 0), to: 999)
        XCTAssertEqual(layout.ordered.last, .sleep)
    }
}
