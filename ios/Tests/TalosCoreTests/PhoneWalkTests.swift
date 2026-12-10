import Foundation
import XCTest
@testable import TalosCore

@MainActor
private final class FixtureStepCounter: PhoneStepCounter {
    var access = PhoneStepAccess.available
    var started: Date?
    var interval: DateInterval?
    var live: (@MainActor (PhoneWalk.Reading) -> Void)?
    var reply: (@MainActor (PhoneWalk.Reading) -> Void)?

    func watch(from: Date, receive: @escaping @MainActor (PhoneWalk.Reading) -> Void) {
        started = from
        live = receive
    }

    func stop() { started = nil }

    func history(_ interval: DateInterval, receive: @escaping @MainActor (PhoneWalk.Reading) -> Void) {
        self.interval = interval
        reply = receive
    }
}

@MainActor
private final class WalkFixture {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let suite = UUID().uuidString
    let sensor = FixtureStepCounter()
    lazy var defaults = UserDefaults(suiteName: suite)!
    var now = Date(timeIntervalSince1970: 1_767_268_800)
    var failFile = false

    init() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false) }

    func recorder() -> PhoneWalkRecorder {
        PhoneWalkRecorder(counter: sensor, defaults: defaults, clock: { self.now }) { owner in
            if self.failFile { throw CocoaError(.fileWriteNoPermission) }
            return self.dir.appendingPathComponent(owner.map { "account-" + $0 } ?? "guest")
        }
    }

    func clean() {
        try? FileManager.default.removeItem(at: dir)
        defaults.removePersistentDomain(forName: suite)
    }
}

final class PhoneWalkTests: XCTestCase {
    @MainActor
    func testFinishAfterRelaunchUsesOnlySavedIntervalIncludingRealZero() async throws {
        let f = try WalkFixture()
        defer { f.clean() }
        let first = f.recorder()
        first.select(owner: nil, session: UUID())
        first.start()
        let start = f.now
        XCTAssertEqual(f.sensor.started, start)
        f.sensor.live?(.steps(4))
        XCTAssertEqual(first.liveReading, .steps(4))
        first.stopWatching()
        f.sensor.live?(.steps(400))
        XCTAssertEqual(first.liveReading, .noReading)
        f.now.addTimeInterval(750)
        let restored = f.recorder()
        restored.select(owner: nil, session: UUID())
        restored.watch()
        XCTAssertEqual(f.sensor.started, start)
        restored.finish()
        XCTAssertEqual(f.sensor.interval, DateInterval(start: start, end: f.now))
        XCTAssertEqual(restored.record.active?.end, f.now)
        f.now.addTimeInterval(60)
        f.sensor.reply?(.steps(0))
        XCTAssertEqual(restored.record.last?.reading, .steps(0))
        XCTAssertEqual(restored.record.last?.walk.end, f.now.addingTimeInterval(-60))
        restored.start()
        restored.cancel()
        restored.reload()
        XCTAssertNil(restored.record.active)
        XCTAssertEqual(restored.record.last?.reading, .steps(0))
    }

    @MainActor
    func testSwitchSealsHistoryAndStaleCallbacksCannotWriteIntoAnotherProfile() async throws {
        let f = try WalkFixture()
        defer { f.clean() }
        let store = f.recorder()
        store.select(owner: nil, session: UUID())
        store.start()
        let guestStart = f.now
        let lateLive = f.sensor.live
        f.now.addTimeInterval(150)
        let guestEnd = f.now
        store.select(owner: "guest", session: UUID())
        XCTAssertNil(store.record.active)
        store.start()
        f.now.addTimeInterval(900)
        lateLive?(.steps(666))
        XCTAssertEqual(store.liveReading, .noReading)
        store.finish()
        let lateResult = f.sensor.reply
        store.select(owner: nil, session: UUID())
        lateResult?(.steps(777))
        XCTAssertNil(store.record.last)
        store.finish()
        XCTAssertEqual(f.sensor.interval, DateInterval(start: guestStart, end: guestEnd))
        f.sensor.reply?(.steps(15))
        XCTAssertEqual(store.record.last?.reading, .steps(15))
        store.select(owner: "guest", session: UUID())
        XCTAssertNil(store.record.last)
        store.finish()
        XCTAssertEqual(f.sensor.interval, DateInterval(start: guestEnd, end: f.now))
        let erasedReply = f.sensor.reply
        XCTAssertTrue(store.erase(owner: "guest"))
        erasedReply?(.steps(888))
        store.reload()
        XCTAssertNil(store.record.last)
        store.select(owner: nil, session: UUID())
        XCTAssertEqual(store.record.last?.reading, .steps(15))
    }

    @MainActor
    func testUnavailableDeniedNoReadingAndExpiredHistoryRemainDistinctFromZero() async throws {
        let f = try WalkFixture()
        defer { f.clean() }
        let store = f.recorder()
        store.select(owner: "one", session: UUID())
        for access in [PhoneStepAccess.unavailable, .denied] {
            f.sensor.access = access
            store.start()
            XCTAssertNil(store.record.active)
            XCTAssertNil(f.sensor.started)
        }
        f.sensor.access = .request
        store.start()
        XCTAssertNotNil(f.sensor.started)
        f.sensor.access = .denied
        f.sensor.live?(.steps(8))
        XCTAssertEqual(store.liveReading, .denied)
        store.finish()
        XCTAssertEqual(store.record.last?.reading, .denied)
        f.sensor.access = .available
        store.start()
        f.sensor.access = .unavailable
        store.finish()
        XCTAssertEqual(store.record.last?.reading, .unavailable)
        f.sensor.access = .available
        store.start()
        f.now.addTimeInterval(7 * 86_400)
        store.finish()
        XCTAssertNil(f.sensor.interval)
        XCTAssertEqual(store.record.last?.reading, .noReading)
        store.start()
        f.now.addTimeInterval(10)
        store.finish()
        f.sensor.reply?(PhoneWalk.Reading(steps: nil))
        XCTAssertEqual(store.record.last?.reading, .noReading)
        store.start()
        f.now.addTimeInterval(10)
        store.finish()
        f.sensor.access = .denied
        f.sensor.reply?(.steps(9))
        XCTAssertEqual(store.record.last?.reading, .denied)
        XCTAssertEqual(PhoneWalk.Reading(steps: -1), .noReading)
        XCTAssertEqual(PhoneWalk.Reading(steps: 0), .steps(0))
    }

    @MainActor
    func testFailedStorageAtSwitchCannotExposeOtherProfilesSteps() async throws {
        let f = try WalkFixture()
        defer { f.clean() }
        let store = f.recorder()
        store.select(owner: "one", session: UUID())
        store.start()
        f.failFile = true
        store.select(owner: "two", session: UUID())
        f.now.addTimeInterval(600)
        f.failFile = false
        store.select(owner: "one", session: UUID())
        store.finish()
        XCTAssertNil(f.sensor.interval)
        XCTAssertEqual(store.record.last?.reading, .noReading)
    }

    @MainActor
    func testIntentionNeedsExistingWalkOnSameLocalDayAndExplicitCompletion() async throws {
        let f = try WalkFixture()
        defer { f.clean() }
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        var walk = PhoneWalk(start: f.now, zone: zone)
        func save(_ choice: EverydayPlan.Choice, _ owner: String?) {
            EverydayPlan.save(choice, owner: owner, day: walk.day, now: f.now, zone: zone, defaults: f.defaults)
        }
        func complete() {
            walk.completeIntention(owner: "one", now: f.now, zone: zone, defaults: f.defaults)
        }
        func choice(_ owner: String?) -> EverydayPlan.Choice? {
            EverydayPlan.choice(owner: owner, day: walk.day, defaults: f.defaults)
        }
        save(.init(.walk), "two")
        complete()
        XCTAssertNil(choice("one"))
        save(.init(.walk), "one")
        complete()
        XCTAssertEqual(choice("one"), .init(.walk))
        walk.end = f.now.addingTimeInterval(3)
        save(.init(.rest), "one")
        complete()
        XCTAssertEqual(choice("one"), .init(.rest))
        save(.init(.walk), "one")
        walk.completeIntention(owner: "one", now: f.now.addingTimeInterval(86_400), zone: zone, defaults: f.defaults)
        XCTAssertEqual(choice("one"), .init(.walk))
        complete()
        XCTAssertEqual(choice("one"), .init(.walk, done: true))
        XCTAssertEqual(choice("two"), .init(.walk))
    }
}
