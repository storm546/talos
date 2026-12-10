import XCTest
@testable import TalosCore

final class IntervalTimerTests: XCTestCase {
    func testAndroidPlansIncludePreparationAndNoFinalRest() {
        let intervals = IntervalPlan(mode: .intervals)
        XCTAssertEqual(intervals.seconds, 465)
        XCTAssertEqual(intervals.phases.last?.kind, .work)
        let tabata = IntervalPlan(mode: .tabata)
        XCTAssertEqual(tabata.seconds, 235)
        XCTAssertEqual(tabata.phases.filter { $0.kind == .work }.count, 8)
        XCTAssertEqual(IntervalPlan(mode: .emom, minutes: 3).phases.map(\.seconds), [5, 60, 60, 60])
        XCTAssertEqual(IntervalPlan(mode: .amrap, minutes: 12).phases.map(\.seconds), [5, 720])
        XCTAssertTrue(IntervalPlan(mode: .stopwatch).phases.isEmpty)
    }

    func testLateUpdateAndSkippedWorkKeepActualCompletedCount() {
        let start = ContinuousClock().now
        var timer = IntervalRun(plan: IntervalPlan(mode: .intervals, work: 5, rest: 2, rounds: 3), now: start)
        timer.update(at: start + .seconds(5))
        timer.skip(at: start + .seconds(6))
        XCTAssertEqual(timer.completedWork, 0)
        XCTAssertEqual(timer.phase?.kind, .rest)
        timer.update(at: start + .seconds(30))
        XCTAssertEqual(timer.completedWork, 2)
        XCTAssertEqual(timer.status, .finished)
        XCTAssertEqual(timer.elapsed(at: start + .seconds(30)), .seconds(20))
    }

    func testPauseExcludesTimeFromRestAdjustmentAndStopwatch() {
        let start = ContinuousClock().now
        var rest = IntervalRun(plan: IntervalPlan(mode: .rest, rest: 30), now: start)
        rest.togglePause(at: start + .seconds(25))
        rest.adjustRest(by: -15, at: start + .seconds(70))
        XCTAssertEqual(rest.remaining(at: start + .seconds(70)), .seconds(1))
        rest.togglePause(at: start + .seconds(70))
        rest.update(at: start + .seconds(72))
        XCTAssertEqual(rest.elapsed(at: start + .seconds(72)), .seconds(26))
        var stopwatch = IntervalRun(plan: IntervalPlan(mode: .stopwatch), now: start)
        stopwatch.togglePause(at: start + .seconds(20))
        stopwatch.stop(at: start + .seconds(30))
        XCTAssertEqual(stopwatch.elapsed(at: start + .seconds(40)), .seconds(20))
    }

    func testCheckInOfferUsesActualElapsedTimeAndExcludesStandaloneRest() {
        let start = ContinuousClock().now
        var stopwatch = IntervalRun(plan: IntervalPlan(mode: .stopwatch), now: start)
        stopwatch.togglePause(at: start + .seconds(29))
        XCTAssertNil(stopwatch.checkInMinutes(at: start + .seconds(300)))
        stopwatch.togglePause(at: start + .seconds(300))
        stopwatch.stop(at: start + .seconds(301))
        XCTAssertEqual(stopwatch.checkInMinutes(at: start + .seconds(301)), 1)

        var amrap = IntervalRun(plan: IntervalPlan(mode: .amrap), now: start)
        amrap.stop(at: start + .seconds(29) + .milliseconds(999))
        XCTAssertNil(amrap.checkInMinutes(at: start + .seconds(200)))

        var rest = IntervalRun(plan: IntervalPlan(mode: .rest, rest: 90), now: start)
        rest.update(at: start + .seconds(90))
        XCTAssertNil(rest.checkInMinutes(at: start + .seconds(90)))
    }

    func testAdjustAndPauseCannotReviveAnExpiredRest() {
        let start = ContinuousClock().now
        let expiredAt = start + .seconds(30) + .milliseconds(10)
        var adjusted = IntervalRun(plan: IntervalPlan(mode: .rest, rest: 30), now: start)
        adjusted.adjustRest(by: 15, at: expiredAt)
        XCTAssertEqual(adjusted.status, .finished)
        XCTAssertEqual(adjusted.elapsed(at: expiredAt), .seconds(30))

        var paused = IntervalRun(plan: IntervalPlan(mode: .rest, rest: 30), now: start)
        paused.togglePause(at: expiredAt)
        XCTAssertEqual(paused.status, .finished)
        XCTAssertEqual(paused.elapsed(at: expiredAt), .seconds(30))
    }

    func testCueScheduleTracksFutureDeadlines() {
        let start = ContinuousClock().now
        var timer = IntervalRun(plan: IntervalPlan(mode: .intervals, work: 8, rest: 4, rounds: 2), now: start)
        XCTAssertEqual(timer.upcomingCues(at: start).map(\.delay), [.seconds(5), .seconds(13), .seconds(17), .seconds(25)])
        timer.togglePause(at: start + .seconds(2))
        XCTAssertTrue(timer.upcomingCues(at: start + .seconds(20)).isEmpty)
        timer.togglePause(at: start + .seconds(20))
        XCTAssertEqual(timer.upcomingCues(at: start + .seconds(20)).first?.delay, .seconds(3))
    }
}
