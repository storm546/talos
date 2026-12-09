import Foundation

public struct ReadinessJumpDay: Decodable, Sendable {
    public struct Factor: Decodable, Sendable {
        public struct Baseline: Decodable, Sendable {
            public let n: Int
            public let needed: Int
            public let ready: Bool
            public let mean: Double?
        }

        public let value: Double?
        public let trials: Int
        public let excluded: Int
        public let state: String
        public let threshold: Double?
        public let baseline: Baseline
    }

    public let day: String
    public let jump: Factor

    private enum CodingKeys: String, CodingKey { case day, factors }
    private enum FactorKey: String, CodingKey { case key }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        day = try values.decode(String.self, forKey: .day)
        var factors = try values.nestedUnkeyedContainer(forKey: .factors)
        while !factors.isAtEnd {
            let item = try factors.superDecoder()
            let key = try item.container(keyedBy: FactorKey.self)
            if try key.decode(String.self, forKey: .key) == "jump" {
                jump = try Factor(from: item)
                return
            }
        }
        throw DecodingError.dataCorruptedError(forKey: .factors, in: values, debugDescription: "Missing readiness jump")
    }
}

public struct ReadinessJumpObservation: Sendable {
    public let date: Date
    public let timeZone: TimeZone

    public init(date: Date, timeZone: TimeZone) {
        self.date = date
        self.timeZone = timeZone
    }
}

public struct JumpSubmission: Codable, Identifiable, Sendable {
    public enum Disposition: String, Codable, Sendable {
        case valid, uncertain, unknownDate
    }

    public let id: UUID
    public let day: String?
    public let heightCm: Double
    public let disposition: Disposition
    public let techniqueTest: String?
    public let clubSessionID: Int?
    let body: Data

    public init(metricsJSON: Data, observation: ReadinessJumpObservation?, id: UUID = UUID()) throws {
        try self.init(metricsJSON: metricsJSON, observation: observation, readiness: true, clubSession: nil, id: id)
    }

    public init(techniqueMetricsJSON: Data, clubSession: ClubTestSession? = nil, id: UUID = UUID()) throws {
        try self.init(metricsJSON: techniqueMetricsJSON, observation: nil, readiness: false, clubSession: clubSession, id: id)
    }

    private init(metricsJSON: Data, observation: ReadinessJumpObservation?, readiness: Bool,
                 clubSession: ClubTestSession?, id: UUID) throws {
        guard let metrics = try JSONSerialization.jsonObject(with: metricsJSON) as? [String: Any],
              let test = metrics["test"] as? String, test == "cmj" || (!readiness && test == "drop_jump"),
              let flight = metrics["flight_time_ms"] as? Double,
              (0...1_500).contains(flight), flight > 0,
              let height = metrics["jump_height_cm"] as? Double, (0...150).contains(height), height > 0,
              let warnings = metrics["warnings"] as? [String], !warnings.contains("no_flight_detected") else {
            throw ClubError.invalidResponse
        }
        if let clubSession, clubSession.cancelled || clubSession.test != test {
            throw ClubError.invalidResponse
        }
        // Keep only the server's jump metrics. The picked movie and its pose frames never enter the queue.
        let metricKeys = ["fps", "flight_time_ms", "jump_height_cm", "knee_flexion_contact_l",
                          "knee_flexion_contact_r", "knee_flexion_peak_l", "knee_flexion_peak_r", "fppa_peak_l",
                          "fppa_peak_r", "knee_ankle_ratio", "flexion_asymmetry_pct", "quality", "warnings"]
        var payload: [String: Any] = ["test": readiness ? "readiness" : test, "client_id": id.uuidString.lowercased()]
        payload["session_id"] = clubSession?.id
        for key in metricKeys {
            guard let value = metrics[key] else { throw ClubError.invalidResponse }
            payload[key] = value
        }
        if let observation {
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = observation.timeZone
            payload["observation_source"] = "camera"
            payload["observed_at"] = formatter.string(from: observation.date)
        } else if readiness {
            payload["observation_source"] = "unknown"
        }

        self.id = id
        day = observation.map { talosDay($0.date, timeZone: $0.timeZone) }
        heightCm = height
        techniqueTest = readiness ? nil : test
        clubSessionID = clubSession?.id
        disposition = readiness && observation == nil ? .unknownDate : warnings.isEmpty ? .valid : .uncertain
        body = try JSONSerialization.data(withJSONObject: payload, options: .sortedKeys)
    }

    func bodyWithoutClubSession() throws -> Data {
        guard var fields = try JSONSerialization.jsonObject(with: body) as? [String: Any],
              clubSessionID != nil, fields.removeValue(forKey: "session_id") != nil else {
            throw ClubError.invalidResponse
        }
        return try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
    }
}

public extension ClubAPI {
    func readinessJump(day: String, session: ClubSession) async throws -> ReadinessJumpDay {
        struct Result: Decodable { let athleteId: Int; let days: [ReadinessJumpDay] }
        try validateReadinessOwner(session)
        let result: Result = try await request("/api/athletes/\(session.user.id)/readiness", token: session.token,
            query: [URLQueryItem(name: "days", value: "1"), URLQueryItem(name: "day", value: day)])
        guard result.athleteId == session.user.id, result.days.count == 1, let dayRow = result.days.first,
              dayRow.day == day else { throw ClubError.invalidResponse }
        return dayRow
    }

    /// Returns whether an unavailable session was dropped from the saved jump.
    func saveJump(_ entry: JumpSubmission, session: ClubSession) async throws -> Bool {
        struct Receipt: Decodable { let id: Int }
        try validateReadinessOwner(session)
        do {
            let result: Receipt = try await request("/api/jumps", method: "POST", token: session.token, body: entry.body)
            guard result.id > 0 else { throw ClubError.invalidResponse }
            return false
        } catch ClubError.jumpSessionUnavailable where entry.clubSessionID != nil {
            try Task.checkCancellation()
            let result: Receipt = try await request("/api/jumps", method: "POST", token: session.token,
                                                     body: entry.bodyWithoutClubSession())
            guard result.id > 0 else { throw ClubError.invalidResponse }
            return true
        }
    }

    private func validateReadinessOwner(_ session: ClubSession) throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
    }
}
