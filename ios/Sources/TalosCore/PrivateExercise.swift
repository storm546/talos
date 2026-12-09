import Foundation

/// An athlete's own catalogue exercise, created through POST /api/exercises.
public struct PrivateExercise: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case strength, plyometric, mobility, conditioning }

    public enum Equipment: String, CaseIterable, Sendable {
        case barbell, dumbbell, kettlebell, machine, cable, smith, bodyweight, pullupBar = "pullup_bar"
        case bench, band, trapBar = "trap_bar", ezBar = "ez_bar", cardioMachine = "cardio_machine", other
    }

    public enum Measure: String, CaseIterable, Sendable {
        case weightReps = "weight_reps", bodyweightReps = "bodyweight_reps"
        case weightedBodyweight = "weighted_bodyweight", assistedBodyweight = "assisted_bodyweight"
        case duration, distanceDuration = "distance_duration"
    }

    public enum Muscle: String, CaseIterable, Sendable {
        case chest, lats, upperBack = "upper_back", traps, frontDelts = "front_delts", sideDelts = "side_delts"
        case rearDelts = "rear_delts", biceps, triceps, forearms, abs, obliques, lowerBack = "lower_back"
        case glutes, quads, hamstrings, adductors, abductors, calves, neck

        var isLowerBody: Bool {
            [.glutes, .quads, .hamstrings, .adductors, .abductors, .calves].contains(self)
        }
    }

    public enum ValidationError: Error, Equatable { case name, nameEn, muscles, cues }

    public var name: String
    public var nameEn: String
    public var kind: Kind
    public var equipment: Equipment?
    public var measure: Measure
    public var musclesPrimary: [Muscle]
    public var musclesSecondary: [Muscle]
    public var cuesBg: [String]
    public var cuesEn: [String]

    public init(name: String = "", nameEn: String = "", kind: Kind = .strength, equipment: Equipment? = nil,
                measure: Measure = .weightReps, musclesPrimary: [Muscle] = [], musclesSecondary: [Muscle] = [],
                cuesBg: [String] = [], cuesEn: [String] = []) {
        self.name = name
        self.nameEn = nameEn
        self.kind = kind
        self.equipment = equipment
        self.measure = measure
        self.musclesPrimary = musclesPrimary
        self.musclesSecondary = musclesSecondary
        self.cuesBg = cuesBg
        self.cuesEn = cuesEn
    }

    struct Clean: Equatable {
        let name: String
        let nameEn: String?
        let cuesBg: [String]
        let cuesEn: [String]
    }

    /// Server limits: names 1-100 characters, up to 20 muscles per list, up to 4 cues of 1-120 characters.
    func validated() throws -> Clean {
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let name = trimmed(name)
        guard (1...100).contains(name.count) else { throw ValidationError.name }
        let english = trimmed(nameEn)
        guard english.count <= 100 else { throw ValidationError.nameEn }
        guard musclesPrimary.count <= 20, musclesSecondary.count <= 20 else { throw ValidationError.muscles }
        func cues(_ rows: [String]) throws -> [String] {
            let rows = rows.map(trimmed)
            guard rows.count <= 4, rows.allSatisfy({ (1...120).contains($0.count) }) else { throw ValidationError.cues }
            return rows
        }
        return Clean(name: name, nameEn: english.isEmpty ? nil : english, cuesBg: try cues(cuesBg), cuesEn: try cues(cuesEn))
    }

    public func validate() throws { _ = try validated() }

    /// club_id is left out: the server assigns the athlete's club and rejects the field for athletes.
    func body() throws -> Data {
        struct Body: Encodable {
            let name: String
            let kind: String
            let lowerBody: Bool
            let equipment: String?
            let measure: String
            let nameEn: String?
            let musclesPrimary: [String]
            let musclesSecondary: [String]
            let cuesBg: [String]?
            let cuesEn: [String]?
        }
        let clean = try validated()
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(Body(
            name: clean.name, kind: kind.rawValue, lowerBody: musclesPrimary.contains(where: \.isLowerBody),
            equipment: equipment?.rawValue, measure: measure.rawValue, nameEn: clean.nameEn,
            musclesPrimary: musclesPrimary.map(\.rawValue), musclesSecondary: musclesSecondary.map(\.rawValue),
            cuesBg: clean.cuesBg.isEmpty ? nil : clean.cuesBg, cuesEn: clean.cuesEn.isEmpty ? nil : clean.cuesEn))
    }

    struct Receipt: Decodable {
        let id: Int
        let ownerId: Int?
        let clubId: Int?
        let name: String
        let nameEn: String?
        let kind: String
        let equipment: String?
        let measure: String
        let lowerBody: Bool
        let musclesPrimary: [String]
        let musclesSecondary: [String]
        let cuesBg: [String]?
        let cuesEn: [String]?
    }

    func matches(_ receipt: Receipt, session: ClubSession) -> Bool {
        guard let clean = try? validated() else { return false }
        return receipt.id > 0 && receipt.ownerId == session.user.id && receipt.clubId == session.user.clubId &&
            receipt.name == clean.name && receipt.nameEn == clean.nameEn && receipt.kind == kind.rawValue &&
            receipt.equipment == equipment?.rawValue && receipt.measure == measure.rawValue &&
            receipt.lowerBody == musclesPrimary.contains(where: \.isLowerBody) &&
            receipt.musclesPrimary == musclesPrimary.map(\.rawValue) &&
            receipt.musclesSecondary == musclesSecondary.map(\.rawValue) &&
            (receipt.cuesBg ?? []) == clean.cuesBg && (receipt.cuesEn ?? []) == clean.cuesEn
    }
}

public extension ClubAPI {
    func createPrivateExercise(_ exercise: PrivateExercise, session: ClubSession) async throws -> TrainingExerciseName {
        try validateTrainingSession(session)
        let body = try exercise.body()
        let receipt: PrivateExercise.Receipt = try await request("/api/exercises", method: "POST", token: session.token,
                                                                 body: body)
        guard exercise.matches(receipt, session: session) else { throw ClubError.invalidResponse }
        return TrainingExerciseName(id: receipt.id, name: receipt.name, nameEn: receipt.nameEn, kind: receipt.kind,
                                    isSharedCatalogueExercise: false)
    }
}
