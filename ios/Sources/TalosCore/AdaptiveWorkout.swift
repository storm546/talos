import Foundation

/// Per-account opt-in shared by the day plan and the weekly card; off until the person turns it on.
public enum AdaptiveLearning {
    public static func preferenceKey(owner: String) -> String { "adaptive.workouts." + owner }
}

/// Offers a lighter plan when the previous comparable workout felt too hard.
public enum AdaptiveWorkout {
    public static let windowDays = 28

    public struct Suggestion: Equatable, Sendable {
        public let evidenceID: UUID
        public let evidenceDay: String
    }

    /// `planExerciseIDs` are the planned exercise IDs in order. Entries saved without
    /// exercise IDs, older than the window, or dated on/after `day` never count.
    public static func suggestion(planExerciseIDs: [Int], day: String, history: [WorkoutReflection],
                                  dismissed: Set<UUID>, paused: Bool = false, hasAdjustment: Bool,
                                  hasActiveDraft: Bool) -> Suggestion? {
        guard !paused, !hasAdjustment, !hasActiveDraft, !planExerciseIDs.isEmpty,
              let today = date(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let latest = history.filter { entry in
            guard entry.workout.exerciseIDs == planExerciseIDs, let seen = date(entry.workout.day),
                  let age = calendar.dateComponents([.day], from: seen, to: today).day else { return false }
            return (1...windowDays).contains(age)
        }.max { $0.workout.startedAt < $1.workout.startedAt }
        guard let latest, latest.after == .tooHard, !dismissed.contains(latest.id) else { return nil }
        return Suggestion(evidenceID: latest.id, evidenceDay: latest.workout.day)
    }

    /// Most recent accepted lighter day for this routine that already has a saved rating.
    public static func lastOutcome(planExerciseIDs: [Int], day: String, accepted: [WorkoutReflectionJournal.Accepted],
                                   history: [WorkoutReflection]) -> (day: String, after: WorkoutReflection.After)? {
        guard let today = date(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let first = calendar.date(byAdding: .day, value: -windowDays, to: today)!
        return accepted.filter { item in
            guard item.exerciseIDs == planExerciseIDs, let seen = date(item.day) else { return false }
            return first <= seen && seen < today
        }.sorted { $0.day > $1.day }
            .lazy.compactMap { item in
                history.first { $0.id == item.workoutID && $0.workout.day == item.day }
                    .map { (day: item.day, after: $0.after) }
            }.first
    }

    private static func date(_ day: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: day)
    }
}
