import Foundation
import XCTest
@testable import TalosCore

final class AdaptiveReplayTests: XCTestCase {
    struct Fixture: Decodable {
        struct Row: Decodable {
            let daysAgo: Int
            let after: WorkoutReflection.After
            let ids: [Int]
        }
        struct Scenario: Decodable {
            let name: String
            let history: [Row]
            let offer: Bool
            let adjusted, activeDraft, paused, dismissed: Bool?
        }
        let today: String
        let plan: [Int]
        let cases: [Scenario]
    }

    func testPhoneOnlyReplay() throws {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "adaptive-workout-replay", withExtension: "json", subdirectory: "Fixtures"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file))
        let calendar = Calendar(identifier: .iso8601)
        let today = try XCTUnwrap(ISO8601DateFormatter().date(from: fixture.today + "T12:00:00Z"))
        for scenario in fixture.cases {
            let history = try scenario.history.map { row in
                let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -row.daysAgo, to: today))
                let exercises = row.ids.map { WorkoutReflection.Exercise(id: $0, sets: [.init(number: 1, reps: 6, load: nil)]) }
                let session = try XCTUnwrap(WorkoutReflection.Workout(id: UUID(), startedAt: date,
                    day: talosDay(date, timeZone: .gmt), title: "Test", before: nil, exercises: exercises))
                return WorkoutReflection(workout: session, after: row.after)
            }
            let suggestion = AdaptiveWorkout.suggestion(planExerciseIDs: fixture.plan, day: fixture.today,
                history: history, dismissed: scenario.dismissed == true ? Set(history.map(\.id)) : [],
                paused: scenario.paused == true, hasAdjustment: scenario.adjusted == true,
                hasActiveDraft: scenario.activeDraft == true)
            XCTAssertEqual(suggestion != nil, scenario.offer, scenario.name)
        }
    }

    func testCheckinHourConsentDuplicatesExpiryAndIsolation() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func time(_ day: Int, _ hour: Int) throws -> Date {
            try XCTUnwrap(ISO8601DateFormatter().date(from: String(format: "2026-12-%02dT%02d:00:00Z", day, hour)))
        }
        func record(_ day: Int, _ hour: Int) throws {
            let now = try time(day, hour)
            ReminderLearning.record(owner: "A", day: talosDay(now, timeZone: .gmt), now: now, zone: .gmt, defaults: defaults)
        }
        func suggestion(_ day: Int, owner: String = "A") throws -> Int? {
            ReminderLearning.suggestedMinutes(owner: owner, now: try time(day, 13), zone: .gmt, defaults: defaults)
        }
        try record(1, 8)
        ReminderLearning.setEnabled(true, owner: "A", defaults: defaults)
        try record(2, 8)
        try record(3, 8)
        try record(3, 11)
        XCTAssertNil(try suggestion(3))
        try record(4, 8)
        XCTAssertEqual(try suggestion(4), 480)
        XCTAssertNil(try suggestion(4, owner: "B"))
        XCTAssertNil(try suggestion(18))
        try record(5, 11)
        XCTAssertNil(try suggestion(5))
        ReminderLearning.setEnabled(false, owner: "A", defaults: defaults)
        ReminderLearning.setEnabled(true, owner: "A", defaults: defaults)
        XCTAssertNil(try suggestion(4))
    }
}
