import Foundation

public struct WorkoutTemplate: Decodable, Identifiable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let exerciseId: Int
        public var exercise: String?
        public let sets: Int
        public let reps: Int
        public let loadKg: Double?
        public let restS: Int?
        public let superset: Int?

        var isValid: Bool {
            exerciseId > 0 && (1...20).contains(sets) && (1...200).contains(reps) &&
                (loadKg.map { (0...1_000).contains($0) } ?? true) &&
                (restS.map { (0...900).contains($0) } ?? true) &&
                (superset.map { (1...20).contains($0) } ?? true)
        }
    }

    public struct Prescription: Codable, Equatable, Sendable {
        public let title: String
        public let items: [Item]

        var isValid: Bool {
            title == title.trimmingCharacters(in: .whitespacesAndNewlines) &&
                (1...100).contains(title.unicodeScalars.count) &&
                (1...30).contains(items.count) && items.allSatisfy(\.isValid)
        }
    }

    public let id: Int
    public let ownerId: Int
    public let clubId: Int?
    public let title: String
    public let items: [Item]

    public var canStart: Bool {
        prescription.isValid && items.allSatisfy { !($0.exercise?.isEmpty ?? true) }
    }

    private var prescription: Prescription { Prescription(title: title, items: items) }

    func isVisible(to session: ClubSession) -> Bool {
        id > 0 && ownerId > 0 &&
            (clubId.map { $0 == session.user.clubId } ?? (ownerId == session.user.id))
    }

    func hasPrescription(_ expected: Prescription) -> Bool {
        let fields = items.map { item in
            var item = item
            item.exercise = nil
            return item
        }
        return Prescription(title: title, items: fields) == expected
    }

    func draft(catalogue: [TrainingExerciseName], recent: [EffectiveDayPlan.PreviousSet],
               now: Date, timeZone: TimeZone) throws -> StrengthWorkoutDraft {
        guard canStart else { throw ClubError.invalidResponse }
        var draft = StrengthWorkoutDraft(title: title, templateId: id, now: now, timeZone: timeZone)
        let day = draft.day
        draft.exercises = items.map { item in
            let exercise = catalogue.first { $0.id == item.exerciseId } ??
                TrainingExerciseName(id: item.exerciseId, name: item.exercise ?? "", nameEn: nil, kind: nil)
            var block = StrengthWorkoutDraft.Exercise(exercise: exercise)
            let previous = EffectiveDayPlan.PreviousSet.latest(recent, exerciseID: item.exerciseId, through: day)
            block.applyPrescription(sets: item.sets, reps: item.reps, loadKg: item.loadKg,
                                    previous: previous, usePreviousLoad: true)
            block.restSeconds = item.restS ?? block.restSeconds
            block.superset = item.superset
            return block
        }
        return draft
    }
}

public extension ClubAPI {
    func workoutTemplates(session: ClubSession) async throws -> [WorkoutTemplate] {
        try validateTrainingSession(session)
        let rows: [WorkoutTemplate] = try await request("/api/workout-templates", token: session.token)
        guard rows.allSatisfy({ $0.isVisible(to: session) }), Set(rows.map(\.id)).count == rows.count else {
            throw ClubError.invalidResponse
        }
        return rows
    }

    func saveWorkoutTemplate(_ prescription: WorkoutTemplate.Prescription,
                             checkingForExisting: Bool = false,
                             session: ClubSession) async throws -> WorkoutTemplate {
        try validateTrainingSession(session)
        guard prescription.isValid, prescription.items.allSatisfy({ $0.exercise == nil }) else {
            throw ClubError.invalidResponse
        }
        if checkingForExisting, let existing = try await workoutTemplates(session: session).first(where: {
            $0.clubId == nil && $0.ownerId == session.user.id && $0.hasPrescription(prescription)
        }) {
            return existing
        }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let template: WorkoutTemplate = try await request("/api/workout-templates", method: "POST", token: session.token,
                                                         body: encoder.encode(prescription))
        guard template.isVisible(to: session), template.clubId == nil, template.hasPrescription(prescription) else {
            throw ClubError.invalidResponse
        }
        return template
    }

    func recentStrengthSets(through day: String, session: ClubSession) async throws -> [EffectiveDayPlan.PreviousSet] {
        try validateTrainingSession(session)
        guard AthleteWeightHistory.date(day) != nil else { throw ClubError.invalidResponse }
        return try await request("/api/set-logs", token: session.token, query: [
            URLQueryItem(name: "to", value: day), URLQueryItem(name: "limit", value: "500")
        ])
    }
}
