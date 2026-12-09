import Foundation

public struct EffectiveDayPlan: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable { case lighter, rest }
    public enum Reason: String, Codable, CaseIterable, Identifiable, Sendable {
        case ill, aches, tired, busy
        public var id: String { rawValue }
    }

    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public let id: Int
        public let exerciseId: Int
        public let exercise: String
        let weekday: Int
        public var sets: Int
        public let reps: Int
        public let repsMax: Int?
        public var loadKg: Double?
        public let rpeTarget: Double?

        var isValid: Bool {
            id > 0 && exerciseId > 0 && !exercise.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                (0...6).contains(weekday) && (1...50).contains(sets) && (1...200).contains(reps) &&
                (repsMax.map { (reps...200).contains($0) } ?? true) &&
                (loadKg.map { (0...1_000).contains($0) } ?? true) &&
                (rpeTarget.map { (0...10).contains($0) } ?? true)
        }

        func lighter() -> Self {
            var reduced = self
            reduced.sets = max(1, sets - 1)
            reduced.loadKg = loadKg.map { floor($0 * 0.9 / 2.5 + 0.5) * 2.5 }
            return reduced
        }
    }

    public struct Plan: Codable, Equatable, Identifiable, Sendable {
        public let id: Int
        public let title: String
        public let notes: String
        public let items: [Item]
    }

    struct LegacyPlan: Decodable, Sendable {
        let id: Int
        let title: String
        let notes: String
        let startsOn: String
        let weeks: Int
        let items: [Item]
    }

    public struct PreviousSet: Codable, Equatable, Sendable {
        let id: Int
        let day: String
        let exerciseId: Int
        let workoutId: Int?
        let setNo: Int
        public let reps: Int
        public let loadKg: Double?
    }

    public let day: String
    public let mode: Mode?
    public let plans: [Plan]
    let recentSets: [PreviousSet]?

    func validated(day requested: String) throws -> Self {
        guard day == requested, AthleteWeightHistory.date(day) != nil, mode != .rest || plans.isEmpty,
              Set(plans.map(\.id)).count == plans.count,
              plans.allSatisfy({ plan in
                  plan.id > 0 && (1...100).contains(plan.title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count) &&
                  !plan.items.isEmpty && plan.items.count <= 60 &&
                  Set(plan.items.map(\.id)).count == plan.items.count && plan.items.allSatisfy(\.isValid)
              }) else { throw ClubError.invalidResponse }
        return self
    }

    static func legacy(day: String, mode: Mode?, plans: [LegacyPlan], recent: [PreviousSet]) throws -> Self {
        guard let date = AthleteWeightHistory.date(day) else { throw ClubError.invalidResponse }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let weekday = (calendar.component(.weekday, from: date) + 5) % 7
        let effective: [Plan] = mode == .rest ? [] : plans.compactMap { plan in
            guard let start = AthleteWeightHistory.date(plan.startsOn), (1...52).contains(plan.weeks),
                  let end = calendar.date(byAdding: .day, value: plan.weeks * 7, to: start),
                  start <= date, date < end else { return nil }
            let items = plan.items.filter { $0.weekday == weekday }
            guard !items.isEmpty else { return nil }
            return Plan(id: plan.id, title: plan.title, notes: plan.notes,
                        items: mode == .lighter ? items.map { $0.lighter() } : items)
        }
        let exercises = Set(effective.flatMap { $0.items.map(\.exerciseId) })
        return try Self(day: day, mode: mode, plans: effective,
                        recentSets: recent.filter { exercises.contains($0.exerciseId) }).validated(day: day)
    }

    func previousSets(for id: Int) -> [PreviousSet] {
        let matching = (recentSets ?? []).filter {
            $0.exerciseId == id && $0.day <= day && (1...50).contains($0.setNo) &&
                (1...200).contains($0.reps) && ($0.loadKg.map { (0...1_000).contains($0) } ?? true)
        }
        guard let latest = matching.max(by: { ($0.day, $0.id) < ($1.day, $1.id) }) else { return [] }
        return matching.filter { $0.day == latest.day && $0.workoutId == latest.workoutId }
            .sorted { ($0.setNo, $0.id) < ($1.setNo, $1.id) }
    }

    func draft(for planID: Int, catalogue: [TrainingExerciseName], now: Date, timeZone: TimeZone) throws -> StrengthWorkoutDraft {
        guard day == talosDay(now, timeZone: timeZone), let plan = plans.first(where: { $0.id == planID }) else {
            throw ClubError.invalidResponse
        }
        var draft = StrengthWorkoutDraft(title: plan.title, planId: plan.id, now: now, timeZone: timeZone)
        draft.exercises = plan.items.map { item in
            let exercise = catalogue.first { $0.id == item.exerciseId } ??
                TrainingExerciseName(id: item.exerciseId, name: item.exercise, nameEn: nil, kind: nil)
            var block = StrengthWorkoutDraft.Exercise(exercise: exercise)
            let previous = previousSets(for: item.exerciseId)
            block.sets = (0..<item.sets).map { index in
                let last = index < previous.count ? previous[index] : nil
                var set = StrengthWorkoutDraft.LiftSet()
                set.reps = String(item.reps)
                let load = item.loadKg ?? (mode == .lighter ? nil : (last ?? previous.last)?.loadKg)
                set.load = load.map { String($0) } ?? ""
                set.previousReps = last?.reps
                set.previousLoadKg = last?.loadKg
                return set
            }
            return block
        }
        return draft
    }
}

public extension ClubAPI {
    func effectiveDayPlan(day: String, language: String, session: ClubSession) async throws -> EffectiveDayPlan {
        try validatePlanSession(session, day: day)
        let date = URLQueryItem(name: "day", value: day)
        do {
            let updated: EffectiveDayPlan = try await request("/api/me/day-plan", token: session.token,
                query: [date, URLQueryItem(name: "include_recent", value: "true")])
            return try updated.validated(day: day)
        } catch ClubError.http(let status) where status == 404 || status == 405 {
            struct Today: Decodable {
                struct Adjustment: Decodable { let mode: EffectiveDayPlan.Mode? }
                struct Plan: Decodable { let adjusted: EffectiveDayPlan.Mode? }
                let day: String
                let adjustment: Adjustment?
                let plan: Plan?
            }
            let today: Today = try await request("/api/me/today", token: session.token,
                query: [date, URLQueryItem(name: "language", value: language)])
            guard today.day == day else { throw ClubError.invalidResponse }
            let mode = today.adjustment?.mode ?? today.plan?.adjusted
            if mode == .rest { return try .legacy(day: day, mode: mode, plans: [], recent: []) }
            let plans: [EffectiveDayPlan.LegacyPlan] = try await request("/api/plans", token: session.token)
            let effective = try EffectiveDayPlan.legacy(day: day, mode: mode, plans: plans, recent: [])
            guard !effective.plans.isEmpty else { return effective }
            let recent: [EffectiveDayPlan.PreviousSet]
            do {
                recent = try await request("/api/set-logs", token: session.token,
                    query: [URLQueryItem(name: "to", value: day), URLQueryItem(name: "limit", value: "500")])
            } catch ClubError.http(let status) where status == 401 || status == 403 {
                throw ClubError.http(status)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                recent = []
            }
            return try .legacy(day: day, mode: mode, plans: plans, recent: recent)
        }
    }

    func adjustDayPlan(_ day: String, mode: EffectiveDayPlan.Mode, reason: EffectiveDayPlan.Reason,
                       session: ClubSession) async throws {
        struct Adjustment: Codable {
            var day: String? = nil
            let mode: EffectiveDayPlan.Mode
            let reason: EffectiveDayPlan.Reason
        }
        try validatePlanSession(session, day: day)
        let body = try JSONEncoder().encode(Adjustment(mode: mode, reason: reason))
        let result: Adjustment = try await request("/api/me/days/\(day)/adjustment", method: "PUT",
                                                    token: session.token, body: body)
        guard result.day == day, result.mode == mode, result.reason == reason else { throw ClubError.invalidResponse }
    }

    func clearDayPlanAdjustment(_ day: String, session: ClubSession) async throws {
        try validatePlanSession(session, day: day)
        do {
            try await requestWithoutResponse("/api/me/days/\(day)/adjustment", method: "DELETE", token: session.token)
        } catch ClubError.http(404) {
            // The chosen day is already back on its original plan.
        }
    }

    private func validatePlanSession(_ session: ClubSession, day: String) throws {
        guard session.server == server, session.user.id > 0, session.user.role == "athlete",
              AthleteWeightHistory.date(day) != nil else { throw ClubError.invalidResponse }
    }
}
