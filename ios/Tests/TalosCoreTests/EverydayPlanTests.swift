import Foundation
import XCTest
@testable import TalosCore

final class EverydayPlanTests: XCTestCase {
    func testSuggestionUsesFreshEvidenceAndLeavesTheChoiceToItsOwner() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-29T21:15:00Z"))
        let today = talosDay(now, timeZone: zone)
        func save(_ choice: EverydayPlan.Choice?, daysAgo: Int, owner: String? = nil) throws {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: now))
            EverydayPlan.save(choice, owner: owner, day: talosDay(date, timeZone: zone),
                              now: date, zone: zone, defaults: defaults)
        }
        func suggest(energy: Int? = nil, owner: String? = nil) -> EverydayPlan.Suggestion? {
            EverydayPlan.suggestion(owner: owner, energy: energy, now: now, zone: zone, defaults: defaults)
        }

        try save(.init(.walk, done: true), daysAgo: 7)
        try save(.init(.walk, done: true), daysAgo: 6)
        try save(.init(.walk), daysAgo: 5)
        XCTAssertNil(suggest())
        try save(.init(.walk, done: true), daysAgo: 5)
        XCTAssertEqual(suggest(), .repeated(.walk, days: 2))
        XCTAssertNil(suggest(owner: "A"))
        try save(.init(.meal, done: true), daysAgo: 4)
        try save(.init(.meal, done: true), daysAgo: 3)
        XCTAssertNil(suggest(energy: 3))
        try save(.init(.meal, done: true), daysAgo: 1)
        XCTAssertEqual(suggest(energy: 5), .repeated(.meal, days: 3))
        XCTAssertEqual(suggest(energy: 1), .lowEnergy(1))
        XCTAssertEqual(suggest(energy: 2)?.action, .rest)
        XCTAssertNil(EverydayPlan.choice(owner: nil, day: today, defaults: defaults))
        try save(.init(.stretch), daysAgo: 0)
        XCTAssertNil(suggest(energy: 1))
        try save(.init(.stretch, done: true), daysAgo: 0)
        XCTAssertNil(suggest())
        try save(nil, daysAgo: 0)
        defaults.set(true, forKey: EverydayPlan.pauseKey(owner: nil))
        XCTAssertNil(suggest(energy: 1))
        XCTAssertNil(suggest())
        XCTAssertEqual(suggest(energy: 2, owner: "A"), .lowEnergy(2))
        defaults.set(false, forKey: EverydayPlan.pauseKey(owner: nil))
        XCTAssertEqual(suggest(), .repeated(.meal, days: 3))
        try save(.init(.rest, done: true), daysAgo: 1, owner: "A")
        try save(.init(.rest, done: true), daysAgo: -1, owner: "A")
        XCTAssertNil(suggest(owner: "A"))
    }

    func testIntentionOnFreshPhoneAndAccountSwitchAcrossMidnight() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-10T22:15:00Z"))
        let day = talosDay(now, timeZone: zone)
        XCTAssertEqual(day, "2026-12-11")
        func write(_ value: EverydayPlan.Choice?, daysAgo: Int = 0, owner: String? = nil) {
            let time = now.addingTimeInterval(-86_400 * Double(daysAgo))
            EverydayPlan.save(value, owner: owner, day: talosDay(time, timeZone: zone), now: time, zone: zone, defaults: defaults)
        }
        XCTAssertNil(EverydayPlan.choice(owner: nil, day: day, defaults: defaults))
        write(.init(.meal, done: true), daysAgo: 7)
        write(.init(.rest, done: true), daysAgo: 6)
        write(.init(.walk))
        XCTAssertEqual(EverydayPlan.choice(owner: nil, day: day, defaults: defaults), .init(.walk))
        write(.init(.walk, done: true))
        write(.init(.walk, done: true))
        XCTAssertEqual(EverydayPlan.completedDays(owner: nil, now: now, zone: zone, defaults: defaults), 2)
        XCTAssertNil(EverydayPlan.choice(owner: "A", day: day, defaults: defaults))
        write(.init(.stretch, done: true), owner: "A")
        write(.init(.walk))
        EverydayPlan.save(.init(.meal), owner: nil, day: "2026-12-10", now: now, zone: zone, defaults: defaults)
        XCTAssertNil(EverydayPlan.choice(owner: nil, day: "2026-12-10", defaults: defaults))
        write(nil)
        XCTAssertNil(EverydayPlan.choice(owner: nil, day: day, defaults: defaults))
        EverydayPlan.clear(owner: nil, defaults: defaults)
        XCTAssertEqual(EverydayPlan.completedDays(owner: nil, now: now, zone: zone, defaults: defaults), 0)
        XCTAssertEqual(EverydayPlan.choice(owner: "A", day: day, defaults: defaults), .init(.stretch, done: true))
    }
}
