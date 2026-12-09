import Foundation

public struct JumpHistoryEntry: Decodable, Identifiable, Sendable {
    public let id: Int
    public let athleteId: Int
    public let createdAt: String
    public let observedLocalDay: String?
    public let observationSource: String?
    public let test: String
    public let flightTimeMs: Double?
    public let jumpHeightCm: Double?
    public let fps: Double
    public let kneeFlexionContactL: Double?
    public let kneeFlexionContactR: Double?
    public let kneeFlexionPeakL: Double?
    public let kneeFlexionPeakR: Double?
    public let fppaPeakL: Double?
    public let fppaPeakR: Double?
    public let kneeAnkleRatio: Double?
    public let flexionAsymmetryPct: Double?
    public let warnings: [String]

    public var hasFlight: Bool {
        (flightTimeMs ?? 0) > 0 && !warnings.contains("no_flight_detected")
    }

    public var estimatedHeight: Double? {
        hasFlight ? jumpHeightCm : nil
    }
}

public struct FormHistoryEntry: Decodable, Identifiable, Sendable {
    public struct Summary: Decodable, Sendable {
        public let repetitionCount: Int
        public let partialCount: Int
        public let unclearCount: Int
        public let holdMs: Int?
        public let inBandMs: Int?
    }

    public struct Repetition: Decodable, Identifiable, Sendable {
        public let index: Int
        public let status: String
        public let reasons: [String]
        public let checks: [String: Double?]?
        public let depth: Double?
        public let kneeFlexionPeakL: Double?
        public let kneeFlexionPeakR: Double?
        public let fppaL: Double?
        public let fppaR: Double?
        public let flexionAsymmetryPct: Double?
        public let descentTimeMs: Double?
        public let ascentTimeMs: Double?

        public var id: Int { index }
    }

    public let id: Int
    public let athleteId: Int
    public let createdAt: String
    public let exercise: String
    public let side: String?
    public let view: String
    public let mode: String?
    public let source: String?
    public let summary: Summary
    public let repetitions: [Repetition]
    public let warnings: [String]

    public var isHold: Bool { mode == "hold" || summary.holdMs != nil }
}

public struct FormHistoryExercise: Decodable, Sendable {
    public struct Check: Decodable, Sendable {
        public let key: String
        public let labelEn: String
        public let labelBg: String
        public let unit: String

        public func label(language: String) -> String {
            language == "bg" ? labelBg : labelEn
        }
    }

    public let id: String
    public let nameEn: String
    public let nameBg: String
    public let checks: [Check]

    public func name(language: String) -> String {
        language == "bg" ? nameBg : nameEn
    }
}

public enum TechniqueHistoryEntry: Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case jumps, form

        fileprivate var path: String { "/api/" + rawValue }
    }

    case jump(JumpHistoryEntry)
    case form(FormHistoryEntry)

    public var id: Int {
        switch self {
        case .jump(let entry): entry.id
        case .form(let entry): entry.id
        }
    }
}

public extension ClubAPI {
    func techniqueHistory(_ kind: TechniqueHistoryEntry.Kind, session: ClubSession,
                          offset: Int, limit: Int) async throws -> [TechniqueHistoryEntry] {
        try validateTechniqueSession(session)
        let query = [
            URLQueryItem(name: "athlete_id", value: String(session.user.id)),
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        switch kind {
        case .jumps:
            let entries: [JumpHistoryEntry] = try await request(kind.path, token: session.token, query: query)
            guard entries.allSatisfy({ $0.athleteId == session.user.id }) else { throw ClubError.invalidResponse }
            return entries.map(TechniqueHistoryEntry.jump)
        case .form:
            let entries: [FormHistoryEntry] = try await request(kind.path, token: session.token, query: query)
            guard entries.allSatisfy({ $0.athleteId == session.user.id }) else { throw ClubError.invalidResponse }
            return entries.map(TechniqueHistoryEntry.form)
        }
    }

    func techniqueCatalogue(session: ClubSession) async throws -> [FormHistoryExercise] {
        try validateTechniqueSession(session)
        return try await request("/api/form/exercises", token: session.token)
    }

    private func validateTechniqueSession(_ session: ClubSession) throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
    }
}
