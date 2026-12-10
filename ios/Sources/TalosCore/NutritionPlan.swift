import Foundation

public struct NutritionPlan: Sendable {
    public enum Phase: String, CaseIterable, Identifiable, Codable, Sendable {
        case maintain, lose, gain
        public var id: String { rawValue }
    }

    public struct Goal: Decodable, Sendable {
        public let phase: Phase
        public let targetWeightKg: Double?
        public let endDate: String?
        public let rateKgWeek: Double
        public let applied: Bool
    }

    public struct Progress: Decodable, Sendable {
        public let athleteId: Int
        public let goal: Goal?
        public let currentTrendKg: Double?
        public let remainingKg: Double?
        public let trendKgWeek: Double?
        public let projectedDate: String?
        public let onTrack: Bool?
    }

    public struct Coaching: Decodable, Sendable {
        public struct Program: Decodable, Sendable {
            let goal: Phase
            public let rateKgWeek: Double
            public let mode: String
            public let expiresOn: String?
            public let expenditureKcal: Int
            private let recommendedTarget: Recommendation

            public var recommendation: NutritionTarget {
                NutritionTarget(kcal: recommendedTarget.calories, proteinG: recommendedTarget.proteinG,
                                carbsG: recommendedTarget.carbsG, fatG: recommendedTarget.fatG)
            }

            private struct Recommendation: Decodable, Sendable {
                let calories: Int
                let proteinG: Int
                let carbsG: Int
                let fatG: Int
            }
        }

        public let athleteId: Int
        public let program: Program?
        public let applied: Bool?
        public let guardrail: String?
    }

    struct ActiveTarget: Decodable, Sendable {
        let athleteId: Int
        let under18: Bool
        let target: NutritionTarget?
    }

    public let progress: Progress
    public let coaching: Coaching
    public let activeTarget: NutritionTarget?
    public let under18: Bool

    init(progress: Progress, coaching: Coaching, active: ActiveTarget, athleteID: Int) throws {
        guard progress.athleteId == athleteID, coaching.athleteId == athleteID, active.athleteId == athleteID else {
            throw ClubError.invalidResponse
        }
        self.progress = progress
        self.coaching = coaching
        activeTarget = active.target
        under18 = active.under18
    }

    public struct GoalWrite: Encodable, Sendable {
        let phase: Phase
        let targetWeightKg: Double?
        let endDate: String?
        let proteinG: Double
        let fatG: Double

        public init?(phase: Phase, targetKg: Double?, endDate: String?, protein: Double, fat: Double, now: Date = .now) {
            guard [protein, fat].allSatisfy({ (0...500).contains($0) }) else { return nil }
            if phase == .maintain {
                guard targetKg == nil, endDate == nil else { return nil }
            } else {
                guard let targetKg, (20...400).contains(targetKg), let endDate,
                      AthleteWeightHistory.date(endDate) != nil, endDate >= Self.firstGoalDay(now: now) else { return nil }
            }
            self.phase = phase
            targetWeightKg = targetKg
            self.endDate = endDate
            proteinG = protein
            fatG = fat
        }

        public static func firstGoalDay(now: Date = .now) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return talosDay(calendar.date(byAdding: .day, value: 7, to: now) ?? now, timeZone: .gmt)
        }

        func payload() throws -> Data {
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            return try encoder.encode(self)
        }

        func agrees(with progress: Progress, athleteID: Int) -> Bool {
            guard progress.athleteId == athleteID, let goal = progress.goal else { return false }
            return goal.phase == phase && goal.targetWeightKg == targetWeightKg && goal.endDate == endDate
        }
    }
}

public extension ClubAPI {
    func nutritionPlan(session: ClubSession) async throws -> NutritionPlan {
        let root = try validateNutritionPlan(session)
        // These reads share the server's limited pool for expensive requests.
        let goal: NutritionPlan.Progress = try await request(root + "/goal", token: session.token)
        let program: NutritionPlan.Coaching = try await request(root + "/program", token: session.token)
        let target: NutritionPlan.ActiveTarget = try await request(root + "/target", token: session.token)
        return try NutritionPlan(progress: goal, coaching: program, active: target, athleteID: session.user.id)
    }

    func saveNutritionGoal(_ goal: NutritionPlan.GoalWrite, session: ClubSession) async throws {
        let root = try validateNutritionPlan(session)
        let result: NutritionPlan.Progress = try await request(root + "/goal", method: "PUT", token: session.token,
                                                               body: goal.payload())
        guard goal.agrees(with: result, athleteID: session.user.id) else { throw ClubError.invalidResponse }
    }

    func checkInNutritionProgram(_ program: NutritionPlan.Coaching.Program, session: ClubSession) async throws {
        struct Payload: Encodable {
            let goal: NutritionPlan.Phase
            let rateKgWeek: Double
            let proteinG: Int
            let fatG: Int
        }
        let root = try validateNutritionPlan(session)
        let target = program.recommendation
        guard let protein = target.proteinG, let fat = target.fatG,
              (0...500).contains(protein), (0...500).contains(fat), (0...2).contains(program.rateKgWeek),
              (program.goal == .maintain) == (program.rateKgWeek == 0) else { throw ClubError.invalidResponse }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(Payload(goal: program.goal, rateKgWeek: program.rateKgWeek, proteinG: protein, fatG: fat))
        let result: NutritionPlan.Coaching = try await request(root + "/program", method: "PUT", token: session.token, body: body)
        guard result.athleteId == session.user.id else { throw ClubError.invalidResponse }
    }

    private func validateNutritionPlan(_ session: ClubSession) throws -> String {
        guard session.server == server, session.user.id > 0, session.user.role == "athlete" else {
            throw ClubError.invalidResponse
        }
        return "/api/athletes/\(session.user.id)/nutrition"
    }
}
