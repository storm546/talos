import Foundation

public struct WorkoutProgram: Decodable, Identifiable, Sendable {
    public struct Day: Decodable, Sendable {
        public struct Exercise: Decodable, Sendable {
            public let exercise: String
            public let exerciseEn: String
            public let sets: Int
            public let reps: Int
            public let restS: Int
            public let hold: Bool
        }

        public let name: String
        public let nameEn: String
        public let items: [Exercise]
    }

    public struct Adoption: Decodable, Sendable {
        public struct Template: Decodable, Sendable {
            public let id: Int
            public let title: String
        }

        let program: String
        public let created: [Template]
        public let missingExercises: [String]
    }

    public let key: String
    public var id: String { key }
    public let titleBg: String
    public let titleEn: String
    public let noteBg: String
    public let noteEn: String
    public let perWeek: Int
    public let days: [Day]

    var isValid: Bool {
        key.range(of: "^[a-z][a-z0-9_]{0,40}$", options: .regularExpression) != nil &&
            (1...7).contains(perWeek) && !days.isEmpty && days.allSatisfy { day in
                !day.items.isEmpty && day.items.allSatisfy { item in
                    (1...20).contains(item.sets) && (1...200).contains(item.reps) && (0...900).contains(item.restS)
                }
            }
    }
}

public extension ClubAPI {
    func workoutPrograms(session: ClubSession) async throws -> [WorkoutProgram] {
        try validateTrainingSession(session)
        let rows: [WorkoutProgram] = try await request("/api/programs", token: session.token)
        guard rows.allSatisfy(\.isValid), Set(rows.map(\.key)).count == rows.count else {
            throw ClubError.invalidResponse
        }
        return rows
    }

    func adoptWorkoutProgram(_ program: WorkoutProgram, session: ClubSession) async throws -> WorkoutProgram.Adoption {
        try validateTrainingSession(session)
        guard program.isValid else { throw ClubError.invalidResponse }
        let result: WorkoutProgram.Adoption = try await request("/api/programs/\(program.key)/adopt",
            method: "POST", token: session.token)
        guard result.program == program.key, result.created.count <= program.days.count,
              result.created.allSatisfy({ $0.id > 0 && !$0.title.isEmpty }),
              Set(result.created.map(\.id)).count == result.created.count else { throw ClubError.invalidResponse }
        return result
    }
}
