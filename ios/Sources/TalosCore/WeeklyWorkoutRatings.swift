import Foundation

/// Counts only the athlete's saved responses within the selected club week.
public struct WeeklyWorkoutRatings: Equatable, Sendable {
    public private(set) var easy = 0
    public private(set) var manageable = 0
    public private(set) var tooHard = 0

    public var total: Int { easy + manageable + tooHard }

    public init?(in range: WeekRange, from reflections: [WorkoutReflection]) {
        let days = range.firstDay...range.lastDay
        for reflection in reflections where days.contains(reflection.workout.day) {
            switch reflection.after {
            case .easy: easy += 1
            case .manageable: manageable += 1
            case .tooHard: tooHard += 1
            }
        }
        guard total > 0 else { return nil }
    }
}
