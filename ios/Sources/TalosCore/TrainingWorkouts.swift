import Foundation

public struct TrainingWorkout: Decodable, Identifiable, Sendable {
    public let id: Int
    public let athleteId: Int
    public let title: String
    public let startedAt: String
    public let endedAt: String?
    public let durationS: Int?
    public let notes: String
    public let sets: Int
    public let exercises: Int
    public let volumeKg: Double
}

public struct TrainingWorkoutDetail: Decodable, Sendable {
    public struct LoggedSet: Decodable, Identifiable, Sendable {
        public let id: Int
        public let athleteId: Int
        public let workoutId: Int
        public let exerciseId: Int
        public let exercise: String
        public let setNo: Int
        public let reps: Int
        public let loadKg: Double?
        public let rpe: Double?
    }

    public struct ExerciseSets: Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let sets: [LoggedSet]
    }

    public let workout: TrainingWorkout
    public let setLogs: [LoggedSet]

    private enum CodingKeys: String, CodingKey { case setLogs }

    public init(from decoder: Decoder) throws {
        workout = try TrainingWorkout(from: decoder)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        setLogs = try values.decode([LoggedSet].self, forKey: .setLogs)
    }

    public var groups: [ExerciseSets] {
        let grouped = Dictionary(grouping: setLogs, by: \.exerciseId)
        var seen = Set<Int>()
        return setLogs.compactMap { first in
            guard seen.insert(first.exerciseId).inserted, let sets = grouped[first.exerciseId] else { return nil }
            return ExerciseSets(id: first.exerciseId, name: first.exercise, sets: sets)
        }
    }

    func belongs(to athleteId: Int, workoutId: Int) -> Bool {
        workout.id == workoutId && workout.athleteId == athleteId &&
            setLogs.allSatisfy { $0.athleteId == athleteId && $0.workoutId == workoutId }
    }
}

public struct TrainingExerciseName: Decodable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let nameEn: String?

    public func title(language: String) -> String {
        if language != "bg", let english = nameEn?.trimmingCharacters(in: .whitespacesAndNewlines), !english.isEmpty {
            return english
        }
        return name
    }
}

public extension ClubAPI {
    func trainingWorkouts(session: ClubSession, offset: Int, limit: Int) async throws -> [TrainingWorkout] {
        try validateTrainingSession(session)
        let query = [
            URLQueryItem(name: "athlete_id", value: String(session.user.id)),
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        let rows: [TrainingWorkout] = try await request("/api/workouts", token: session.token, query: query)
        guard rows.allSatisfy({ $0.athleteId == session.user.id }) else { throw ClubError.invalidResponse }
        return rows
    }

    func trainingWorkout(id: Int, session: ClubSession) async throws -> TrainingWorkoutDetail {
        try validateTrainingSession(session)
        let detail: TrainingWorkoutDetail = try await request("/api/workouts/\(id)", token: session.token)
        guard detail.belongs(to: session.user.id, workoutId: id) else { throw ClubError.invalidResponse }
        return detail
    }

    func trainingExerciseNames(session: ClubSession) async throws -> [TrainingExerciseName] {
        try validateTrainingSession(session)
        return try await request("/api/exercises", token: session.token)
    }

    private func validateTrainingSession(_ session: ClubSession) throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
    }
}
