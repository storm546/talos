import Foundation

public struct AthleteRecords: Decodable, Sendable {
    public struct Record: Decodable, Identifiable, Sendable {
        public struct Previous: Decodable, Sendable {
            public let value: Double
            public let date: String
            public let reps: Int?
        }

        public let measure: String
        public let source: String
        public let sourceId: Int
        public let value: Double
        public let unit: String
        public let date: String
        public let `new`: Bool
        public let previous: Previous?
        public let view: String?
        public let fpsClass: Int?
        public let exerciseId: Int?
        public let exercise: String?
        public let nameEn: String?
        public let nameBg: String?
        public let reps: Int?
        public let leg: String?
        public let distanceM: Double?
        public let start: String?
        public let test: String?

        public var id: String { "\(source)/\(sourceId)/\(measure)" }
    }

    public struct StrengthGroup: Identifiable, Sendable {
        public let id: Int
        public let records: [Record]
    }

    public let athleteId: Int
    public let excludedJumps: Int
    public let records: [Record]

    public var strength: [StrengthGroup] {
        let rows = records.filter { $0.source == "set_log" }
        let groups = Dictionary(grouping: rows, by: \.exerciseId)
        var known = Set<Int>()
        return rows.compactMap { row in
            guard let id = row.exerciseId, known.insert(id).inserted, let records = groups[id] else { return nil }
            let order = ["heaviest_set", "most_reps", "estimated_1rm"]
            let ordered = records.sorted { (order.firstIndex(of: $0.measure) ?? order.count) <
                (order.firstIndex(of: $1.measure) ?? order.count) }
            return StrengthGroup(id: id, records: ordered)
        }
    }
}

public extension ClubAPI {
    func athleteRecords(session: ClubSession) async throws -> AthleteRecords {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
        let reply: AthleteRecords = try await request("/api/athletes/\(session.user.id)/records", token: session.token)
        guard reply.athleteId == session.user.id else { throw ClubError.invalidResponse }
        return reply
    }
}
