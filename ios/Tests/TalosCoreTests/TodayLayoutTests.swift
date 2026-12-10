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

    func testWeekPlacementUsesDistinctLocalDaysAndHonorsVisibleOrder() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        // March 30 locally, on the week of the spring clock change.
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-29T22:30:00Z"))
        let ratings = ["2026-03-23", "2026-03-24", "2026-03-24", "2026-03-29", "2026-03-30", "2026-03-31"]
        var layout = TodayLayout()
        layout.setHidden(true, card: .readiness)
        let dates = layout.weekPlacementEvidence(ratedDays: Set(ratings), through: now, timeZone: zone)
        XCTAssertEqual(dates.map { talosDay($0, timeZone: zone) }, ["2026-03-24", "2026-03-29", "2026-03-30"])
        XCTAssertTrue(layout.weekPlacementEvidence(ratedDays: Set(ratings.filter { $0 != "2026-03-29" }),
                                                   through: now, timeZone: zone).isEmpty)
        layout.setHidden(true, card: .week)
        XCTAssertTrue(layout.weekPlacementEvidence(ratedDays: Set(ratings), through: now, timeZone: zone).isEmpty)
        layout.setHidden(false, card: .week)
        layout.move(IndexSet(integer: try XCTUnwrap(layout.visible.firstIndex(of: .week))), to: 0)
        XCTAssertEqual(layout.visible.first, .week)
        XCTAssertEqual(layout.ordered.first, .readiness, "A hidden card keeps its original slot.")
        XCTAssertTrue(layout.weekPlacementEvidence(ratedDays: Set(ratings), through: now, timeZone: zone).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(TodayLayout.self, from: JSONEncoder().encode(layout)), layout)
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
