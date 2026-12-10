import Foundation
import XCTest
@testable import TalosCore

final class WeeklyWorkoutRatingsTests: XCTestCase {
    func testCountsOnlySavedOutcomesWithinSelectedWeek() throws {
        let week = try XCTUnwrap(WeekRange(id: "2026-W50"))
        let earlier = try entry(day: "2026-12-06", feeling: .tooHard)
        let monday = try entry(day: "2026-12-07", feeling: .easy)
        let sunday = try entry(day: "2026-12-13", feeling: .manageable)
        let later = try entry(day: "2026-12-14", feeling: .tooHard)
        XCTAssertNil(WeeklyWorkoutRatings(in: week, from: [earlier, later]))

        let counts = try XCTUnwrap(WeeklyWorkoutRatings(in: week, from: [later, sunday, earlier, monday]))
        XCTAssertEqual(counts.total, 2)
        XCTAssertEqual(counts.easy, 1)
        XCTAssertEqual(counts.manageable, 1)
        XCTAssertEqual(counts.tooHard, 0)
    }

    private func entry(day: String, feeling: WorkoutReflection.After) throws -> WorkoutReflection {
        let workout = try XCTUnwrap(WorkoutReflection.Workout(
            id: UUID(), startedAt: .distantPast, day: day, title: "Strength", before: nil,
            exercises: [.init(id: 1, sets: [.init(number: 1, reps: 6, load: nil)])]
        ))
        return WorkoutReflection(workout: workout, after: feeling)
    }
}
