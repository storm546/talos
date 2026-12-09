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
    public let clientId: String?
    public let templateId: Int?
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

public struct TrainingExerciseName: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let nameEn: String?
    public let kind: String?
    /// Old cached rows did not record ownership. They need a fresh catalogue row before camera matching.
    public let isSharedCatalogueExercise: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, name, nameEn, kind, ownerId, isSharedCatalogueExercise
    }

    init(id: Int, name: String, nameEn: String?, kind: String?, isSharedCatalogueExercise: Bool? = nil) {
        self.id = id
        self.name = name
        self.nameEn = nameEn
        self.kind = kind
        self.isSharedCatalogueExercise = isSharedCatalogueExercise
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(Int.self, forKey: .id)
        name = try fields.decode(String.self, forKey: .name)
        nameEn = try fields.decodeIfPresent(String.self, forKey: .nameEn)
        kind = try fields.decodeIfPresent(String.self, forKey: .kind)
        if fields.contains(.ownerId) {
            isSharedCatalogueExercise = try fields.decodeIfPresent(Int.self, forKey: .ownerId) == nil
        } else {
            isSharedCatalogueExercise = try fields.decodeIfPresent(Bool.self, forKey: .isSharedCatalogueExercise)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(id, forKey: .id)
        try fields.encode(name, forKey: .name)
        try fields.encodeIfPresent(nameEn, forKey: .nameEn)
        try fields.encodeIfPresent(kind, forKey: .kind)
        try fields.encodeIfPresent(isSharedCatalogueExercise, forKey: .isSharedCatalogueExercise)
    }

    public var defaultRestSeconds: Int {
        switch kind {
        case "strength": 120
        case "plyometric": 90
        case "mobility": 45
        default: 60
        }
    }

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
        let items: [TrainingExerciseName] = try await request("/api/exercises", token: session.token)
        var seen = Set<Int>()
        return items.filter { $0.id > 0 && !$0.name.isEmpty && seen.insert($0.id).inserted }
    }

    func submitStrengthWorkout(_ pending: StrengthWorkoutSubmission, session: ClubSession) async throws -> Int {
        try validateTrainingSession(session)
        let result: TrainingWorkout = try await request("/api/workouts", method: "POST", token: session.token,
                                                        body: pending.body)
        guard pending.matches(result, athleteID: session.user.id) else { throw ClubError.invalidResponse }
        return result.id
    }

    func submitStrengthSet(_ set: StrengthWorkoutSubmission.SetRequest, workoutID: Int,
                           session: ClubSession) async throws {
        struct Receipt: Decodable {
            let id: Int
            let athleteId: Int
            let clientId: String
            let workoutId: Int
            let exerciseId: Int
            let planId: Int?
            let day: String
            let setNo: Int
            let reps: Int
            let loadKg: Double?
            let rpe: Double?
        }
        try validateTrainingSession(session)
        let result: Receipt = try await request("/api/set-logs", method: "POST", token: session.token, body: set.body)
        guard result.id > 0, result.athleteId == session.user.id, result.clientId == set.id.uuidString.lowercased(),
              result.workoutId == workoutID, result.exerciseId == set.exerciseID, result.planId == set.planId, result.day == set.day,
              result.setNo == set.ordinal, result.reps == set.reps, result.loadKg == set.loadKg, result.rpe == set.rpe else {
            throw ClubError.invalidResponse
        }
    }

    internal func validateTrainingSession(_ session: ClubSession) throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
    }
}
