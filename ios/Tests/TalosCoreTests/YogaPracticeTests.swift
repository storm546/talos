import XCTest
@testable import TalosCore

final class YogaPracticeTests: XCTestCase {
    func testDefaultSessionsKeepTheirPlannedPoses() {
        for option in YogaOption.allCases {
            let steps = YogaPlan.steps(for: option, settings: YogaSettings(), conditions: [])
            XCTAssertEqual(steps.map(\.pose), option.plan.map(\.pose), option.rawValue)
            XCTAssertEqual(steps.map(\.seconds), option.plan.map(\.seconds), option.rawValue)
            XCTAssertFalse(YogaPlan.adapted(option, steps))
            XCTAssertGreaterThanOrEqual(steps.count, 3)
        }
    }

    func testChairOnlyMorningNeverNeedsTheFloorOrAStandingSupport() {
        let steps = YogaPlan.steps(for: .morning, settings: YogaSettings(chairOnly: true), conditions: [])
        XCTAssertTrue(steps.allSatisfy { !$0.pose.spec.floor && $0.pose.spec.prop != .support })
        XCTAssertTrue(steps.allSatisfy { $0.pose.spec.prop == .seat })
        XCTAssertTrue(YogaPlan.adapted(.morning, steps))
        XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $0.pose != $1.pose }, "A repeated pose in a row is dropped")
    }

    func testHealthTopicsSwapUnsuitablePoses() {
        let pregnancy = YogaPlan.steps(for: .back, settings: YogaSettings(), conditions: ["pregnancy"])
        XCTAssertTrue(pregnancy.allSatisfy { !$0.pose.spec.onBack && !$0.pose.spec.onFront })
        let pressure = YogaPlan.steps(for: .standing, settings: YogaSettings(), conditions: ["hypertension"])
        XCTAssertTrue(pressure.allSatisfy { !$0.pose.spec.headDown })
        let joints = YogaPlan.steps(for: .evening, settings: YogaSettings(), conditions: ["joint_pain"])
        XCTAssertTrue(joints.allSatisfy { !$0.pose.spec.floor })
        XCTAssertEqual(YogaPlan.steps(for: .quiet, settings: YogaSettings(chairOnly: true), conditions: ["pregnancy"]).map(\.pose),
                       YogaOption.quiet.plan.map(\.pose))
    }

    func testPaceScalesHoldsToFiveSecondStepsWithAFloor() {
        let short = YogaPlan.steps(for: .seated, settings: YogaSettings(pace: .short), conditions: [])
        XCTAssertEqual(short.first?.seconds, 35)
        XCTAssertTrue(short.allSatisfy { $0.seconds >= 20 && $0.seconds % 5 == 0 })
        let long = YogaPlan.steps(for: .seated, settings: YogaSettings(pace: .long), conditions: [])
        XCTAssertEqual(long.first?.seconds, 90)
        XCTAssertEqual(YogaPace.short.longer, .usual)
        XCTAssertEqual(YogaPace.long.longer, .long)
        XCTAssertEqual(YogaPace.short.shorter, .short)
    }

    func testTimerWaitsForStartSwitchesSidesAndAdvances() {
        let steps = YogaPlan.steps(for: .seated, settings: YogaSettings(), conditions: [])
        var practice = YogaPractice(option: .seated, steps: Array(steps.dropFirst(2)))
        XCTAssertEqual(practice.currentStep?.pose, .seatedSide)
        XCTAssertEqual(practice.tick(10), .none)
        XCTAssertEqual(practice.left, 60)
        practice.toggle(now: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(practice.tick(29), .none)
        XCTAssertEqual(practice.tick(1), .switchSides)
        XCTAssertTrue(practice.switched)
        XCTAssertEqual(practice.tick(30), .stepDone)
        XCTAssertEqual(practice.stepIndex, 1)
        XCTAssertFalse(practice.switched)
        XCTAssertFalse(practice.paused)
        XCTAssertTrue(practice.counted)
        practice.previous()
        XCTAssertEqual(practice.left, 60)
        while !practice.finished { practice.next() }
        XCTAssertNil(practice.activity)
        XCTAssertNil(practice.currentStep)
        XCTAssertEqual(practice.tick(5), .none)
    }

    func testTappingThroughIsNotASession() {
        var practice = YogaPractice(option: .quiet, steps: YogaPlan.steps(for: .quiet, settings: YogaSettings(), conditions: []))
        practice.toggle()
        _ = practice.tick(20)
        while !practice.finished { practice.next() }
        XCTAssertFalse(practice.counted)
    }

    func testRestoresOnlyAValidPosition() throws {
        var practice = YogaPractice(option: .back, steps: YogaPlan.steps(for: .back, settings: YogaSettings(), conditions: []))
        practice.next()
        let restored = try XCTUnwrap(YogaPractice(activity: XCTUnwrap(practice.activity), settings: YogaSettings(), conditions: []))
        XCTAssertEqual(restored.option, .back)
        XCTAssertEqual(restored.stepIndex, 1)
        XCTAssertTrue(restored.paused)
        XCTAssertNil(YogaPractice(activity: "back:-1", settings: YogaSettings(), conditions: []))
        XCTAssertNil(YogaPractice(activity: "quiet:4", settings: YogaSettings(), conditions: []))
        XCTAssertNil(YogaPractice(activity: "standing", settings: YogaSettings(), conditions: []))
        XCTAssertNil(YogaPractice(activity: "headstand:0", settings: YogaSettings(), conditions: []))
    }

    func testWeekCountsFromMondayAndStreakEndsTodayOrYesterday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        func day(_ value: Int, hour: Int = 9) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: value, hour: hour))!
        }
        // Friday 11 December 2026; the week starts on Monday the 7th.
        let history = [YogaEntry(at: day(6), option: "seated", seconds: 600),
                       YogaEntry(at: day(8), option: "seated", seconds: 600),
                       YogaEntry(at: day(9), option: "quiet", seconds: 270),
                       YogaEntry(at: day(10), option: "back", seconds: 900)]
        let week = YogaWeek(history: history, today: day(11, hour: 20), calendar: calendar)
        XCTAssertEqual(week.sessions, 3)
        XCTAssertEqual(week.minutes, 30)
        XCTAssertEqual(week.streak, 3)
        XCTAssertEqual(YogaWeek(history: history, today: day(13), calendar: calendar).streak, 0)
        XCTAssertEqual(YogaWeek(history: [], today: day(11), calendar: calendar), YogaWeek(history: [], today: day(1), calendar: calendar))
    }
}
