import Foundation
import XCTest
@testable import TalosCore

final class EverydayPlanTests: XCTestCase {
    func testDismissalsAccumulateAndUndoTogetherForOneProfileAndLocalDay() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-29T21:15:00Z"))
        let day = talosDay(now, timeZone: zone)
        let owner = "profile"
        for daysAgo in [2, 1] {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: now))
            EverydayPlan.save(.init(.walk, done: true), owner: owner, day: talosDay(date, timeZone: zone),
                              now: date, zone: zone, defaults: defaults)
        }
        func suggest(_ energy: Int?, owner: String? = "profile") -> EverydayPlan.Suggestion? {
            EverydayPlan.suggestion(owner: owner, energy: energy, now: now, zone: zone, defaults: defaults)
        }
        func dismiss(_ action: EverydayPlan.Action?, displayedDay: String? = nil) {
            EverydayPlan.updateDismissals(action, owner: owner, day: displayedDay ?? day,
                                          now: now, zone: zone, defaults: defaults)
        }
        XCTAssertEqual(suggest(nil), .repeated(.walk, days: 2))
        dismiss(.walk, displayedDay: "2026-03-29")
        XCTAssertEqual(suggest(nil), .repeated(.walk, days: 2))
        dismiss(.walk)
        XCTAssertNil(suggest(nil))
        XCTAssertEqual(suggest(1), .lowEnergy(1))
        dismiss(.rest)
        XCTAssertNil(suggest(1))
        XCTAssertNil(suggest(nil))
        XCTAssertEqual(suggest(1, owner: nil), .lowEnergy(1))
        XCTAssertTrue(EverydayPlan.hasDismissalsToday(owner: owner, now: now, zone: zone, defaults: defaults))
        XCTAssertFalse(EverydayPlan.hasDismissalsToday(owner: nil, now: now, zone: zone, defaults: defaults))
        EverydayPlan.save(.init(.meal), owner: owner, day: day, now: now, zone: zone, defaults: defaults)
        dismiss(nil)
        XCTAssertEqual(EverydayPlan.choice(owner: owner, day: day, defaults: defaults), .init(.meal))
        XCTAssertNil(suggest(1))
        EverydayPlan.save(nil, owner: owner, day: day, now: now, zone: zone, defaults: defaults)
        XCTAssertEqual(suggest(1), .lowEnergy(1))
        XCTAssertEqual(suggest(nil), .repeated(.walk, days: 2))
        XCTAssertFalse(EverydayPlan.hasDismissalsToday(owner: owner, now: now, zone: zone, defaults: defaults))
    }

    func testTwoDistinctRecentDismissalDaysWithholdOnlyHabitAndExpireOnLocalDays() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-29T21:15:00Z"))
        let today = talosDay(now, timeZone: zone)
        func date(_ offset: Int) throws -> Date { try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: now)) }
        let key = "everyday.dismissals.guest"
        defaults.set(21, forKey: key)
        XCTAssertFalse(EverydayPlan.hasDismissalsToday(owner: nil, now: now, zone: zone, defaults: defaults))
        XCTAssertNil(defaults.object(forKey: key))
        defaults.set(["2026-03-23": ["rest"], "2026-03-24": ["rest", "rest", 7, "typo"] as [Any],
                      "2026-03-26a": ["rest"], "2026-03-27": 1, "2026-03-31": ["rest"]], forKey: key)
        for offset in [-3, -2] {
            let when = try date(offset)
            EverydayPlan.save(.init(.rest, done: true), owner: nil, day: talosDay(when, timeZone: zone),
                              now: when, zone: zone, defaults: defaults)
        }
        func suggest(_ energy: Int?, at date: Date) -> EverydayPlan.Suggestion? {
            EverydayPlan.suggestion(owner: nil, energy: energy, now: date, zone: zone, defaults: defaults)
        }
        XCTAssertEqual(suggest(nil, at: now), .repeated(.rest, days: 2))
        XCTAssertEqual(defaults.dictionary(forKey: key) as? [String: [String]], ["2026-03-24": ["rest"]])
        EverydayPlan.updateDismissals(.rest, owner: nil, day: today, now: now, zone: zone, defaults: defaults)
        XCTAssertNil(suggest(1, at: now))
        XCTAssertNil(suggest(nil, at: now))
        let tomorrow = try date(1)
        XCTAssertEqual(suggest(nil, at: tomorrow), .repeated(.rest, days: 2))
        let tomorrowKey = talosDay(tomorrow, timeZone: zone)
        EverydayPlan.updateDismissals(.rest, owner: nil, day: tomorrowKey, now: tomorrow, zone: zone, defaults: defaults)
        let next = try date(2)
        XCTAssertNil(suggest(nil, at: next))
        XCTAssertEqual(suggest(2, at: next), .lowEnergy(2))
        EverydayPlan.updateDismissals(.rest, owner: nil, day: talosDay(next, timeZone: zone),
                                      now: next, zone: zone, defaults: defaults)
        XCTAssertNil(suggest(2, at: next))
        EverydayPlan.updateDismissals(nil, owner: nil, day: talosDay(next, timeZone: zone),
                                      now: next, zone: zone, defaults: defaults)
        XCTAssertNil(suggest(nil, at: next))
        XCTAssertEqual(suggest(2, at: next), .lowEnergy(2))
        EverydayPlan.clear(owner: nil, defaults: defaults)
        XCTAssertNil(defaults.object(forKey: key))
    }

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
