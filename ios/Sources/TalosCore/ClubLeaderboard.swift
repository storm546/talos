import Foundation

public struct ClubLeaderboard: Decodable, Sendable {
    public enum Measure: String, CaseIterable, Identifiable, Decodable, Sendable {
        case activeDays = "active_days"
        case volume
        case jumpHeight = "jump_height"

        public var id: String { rawValue }
    }

    public enum Period: String, CaseIterable, Identifiable, Decodable, Sendable {
        case days30 = "30"
        case days90 = "90"
        case all

        public var id: String { rawValue }
    }

    public struct Row: Decodable, Sendable {
        public let name: String
        public let value: Double
        public let fpsClass: Int
        public let you: Bool
        public let rank: Int
    }

    public struct Visibility: Decodable, Sendable {
        public let leaderboardOptIn: Bool
        public let leaderboardAllowed: Bool
        public let under18: Bool
        public let shown: Bool
    }

    public let measure: Measure
    public let period: Period
    public let rows: [Row]
    public let me: Visibility?
}

public extension ClubAPI {
    func clubLeaderboard(_ measure: ClubLeaderboard.Measure, period: ClubLeaderboard.Period,
                         session: ClubSession) async throws -> ClubLeaderboard {
        guard session.server == server else { throw ClubError.invalidResponse }
        let board: ClubLeaderboard = try await request("/api/clubs/me/leaderboard", token: session.token, query: [
            URLQueryItem(name: "measure", value: measure.rawValue),
            URLQueryItem(name: "period", value: period.rawValue)
        ])
        guard board.measure == measure, board.period == period,
              (board.me != nil) == (session.user.role == "athlete"),
              board.me?.shown == true || !board.rows.contains(where: \.you) else { throw ClubError.invalidResponse }
        return board
    }

    func setLeaderboardOptIn(_ enabled: Bool, session: ClubSession) async throws {
        struct Choice: Encodable { let leaderboardOptIn: Bool }

        guard session.server == server, session.user.role == "athlete" else { throw ClubError.invalidResponse }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let receipt: ClubLeaderboard.Visibility = try await request("/api/me/profile", method: "PATCH",
            token: session.token, body: encoder.encode(Choice(leaderboardOptIn: enabled)))
        guard receipt.leaderboardOptIn == enabled else { throw ClubError.invalidResponse }
    }
}
