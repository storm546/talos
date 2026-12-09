import TalosCore

@MainActor
enum WorkoutReflectionStore {
    static let journal = WorkoutReflectionJournal { session in
        try StrengthWorkoutStore.protectedFile(in: "WorkoutReflections", for: session)
    }
}
