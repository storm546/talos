import Foundation
import XCTest
@testable import TalosCore

final class EverydayPlanTests: XCTestCase {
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
