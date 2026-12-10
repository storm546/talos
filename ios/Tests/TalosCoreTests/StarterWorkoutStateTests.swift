import XCTest
@testable import TalosCore

final class StarterWorkoutStateTests: XCTestCase {
    func testMovementOrder() {
        var s = StarterWorkoutState()
        s.start(.short)
        XCTAssertEqual(s.total, 5)
        var seen: [StarterWorkoutState.Movement] = []
        while s.session != nil { seen.append(s.movement!); s.advance(done: true) }
        XCTAssertEqual(seen, [.march, .chair, .wall, .heels, .ease])
        s.start(.long)
        XCTAssertEqual(s.total, 8)
        XCTAssertEqual(StarterWorkoutState.Session.long.movements,
                       [.march, .chair, .wall, .heels, .chair, .wall, .heels, .ease])
        s.start(.ownPlan)
        XCTAssertEqual(s.movement, .ownPlan)
        XCTAssertEqual(s.total, 1)
    }

    func testCompletionAndSkips() {
        var s = StarterWorkoutState()
        s.start(.short)
        (0..<5).forEach { _ in s.advance(done: true) }
        XCTAssertEqual(s.completions, 1)
        XCTAssertEqual(s.lastSession, .short)
        XCTAssertEqual(s.lastDone, 5)
        s.start(.short)
        s.advance(done: false)
        (0..<4).forEach { _ in s.advance(done: true) }
        XCTAssertEqual(s.completions, 1)
        XCTAssertEqual(s.lastDone, 4)
    }

    func testEarlyStopCountsCurrentAndKeepsOrigin() {
        let t = Date(timeIntervalSince1970: 1_000)
        var s = StarterWorkoutState()
        s.start(.long, now: t)
        s.advance(done: true)
        s.advance(done: true)
        XCTAssertEqual(s.startedAt, t)
        s.advance(done: true, finish: true)
        XCTAssertNil(s.session)
        XCTAssertNil(s.startedAt)
        XCTAssertEqual(s.lastDone, 3)
        XCTAssertEqual(s.completions, 0)
        s.advance(done: true)
        XCTAssertEqual(s.lastDone, 3)
    }

    func testOwnPlanDoneCompletes() {
        var s = StarterWorkoutState()
        s.start(.ownPlan)
        s.advance(done: true)
        XCTAssertEqual(s.completions, 1)
        s.start(.ownPlan)
        s.advance(done: false, finish: true)
        XCTAssertEqual(s.lastDone, 0)
        XCTAssertEqual(s.completions, 1)
    }

    func testResetKeepsPartialResultOnly() {
        var s = StarterWorkoutState()
        s.start(.short)
        s.resetActive()
        XCTAssertNil(s.lastSession)
        s.start(.short)
        s.advance(done: true)
        s.advance(done: false)
        s.resetActive()
        XCTAssertEqual(s.lastSession, .short)
        XCTAssertEqual(s.lastDone, 1)
        XCTAssertNil(s.session)
    }

    func testResumeRoundTrip() throws {
        var s = StarterWorkoutState()
        s.start(.long, now: Date(timeIntervalSince1970: 500))
        s.advance(done: true)
        let back = try JSONDecoder().decode(StarterWorkoutState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func decode(_ json: String) throws -> StarterWorkoutState {
        try JSONDecoder().decode(StarterWorkoutState.self, from: Data(json.utf8))
    }

    func testCorruptedInput() throws {
        XCTAssertEqual(try decode("{}"), StarterWorkoutState())
        XCTAssertEqual(try decode("[1]"), StarterWorkoutState())
        let bad = try decode(#"{"session":"bogus","step":"x","done":9,"lastSession":"nope","lastDone":7,"completions":-3}"#)
        XCTAssertEqual(bad, StarterWorkoutState())
        let range = try decode(#"{"session":"short","step":9,"done":9,"lastDone":1}"#)
        XCTAssertNil(range.session)
        XCTAssertEqual(range.step, 0)
        let partial = try decode(#"{"session":"short","step":2,"done":8}"#)
        XCTAssertEqual(partial.session, .short)
        XCTAssertEqual(partial.step, 2)
        XCTAssertEqual(partial.done, 2)
        XCTAssertNil(partial.lastSession)
        let legacy = try decode(#"{"session":"short","step":1,"done":1}"#)
        XCTAssertEqual(legacy.session, .short)
        XCTAssertNil(legacy.startedAt)
        let live = try decode(#"{"session":"long","step":3,"done":99,"lastSession":"short","lastDone":99}"#)
        XCTAssertEqual(live.session, .long)
        XCTAssertEqual(live.done, 3)
        XCTAssertEqual(live.lastDone, 5)
        let neg = try decode(#"{"session":"short","step":-1}"#)
        XCTAssertNil(neg.session)
    }
}
