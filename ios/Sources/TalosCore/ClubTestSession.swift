import Foundation

public struct ClubTestSession: Decodable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    public let startsAt: Date
    public let place: String
    public let test: String
    public let trials: Int
    public let jumpCount: Int
    public let cancelled: Bool

    private enum CodingKeys: String, CodingKey { case id, title, startsAt, place, test, trials, jumpCount, cancelled }

    public init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        id = try row.decode(Int.self, forKey: .id)
        title = try row.decode(String.self, forKey: .title)
        place = try row.decode(String.self, forKey: .place)
        test = try row.decode(String.self, forKey: .test)
        trials = try row.decode(Int.self, forKey: .trials)
        jumpCount = try row.decode(Int.self, forKey: .jumpCount)
        let date = try row.decode(String.self, forKey: .startsAt)
        guard let start = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(date))
                ?? (try? Date.ISO8601FormatStyle().parse(date)),
              id > 0, test == "cmj" || test == "drop_jump", (1...5).contains(trials), jumpCount >= 0 else {
            throw ClubError.invalidResponse
        }
        startsAt = start
        if let flag = try? row.decode(Bool.self, forKey: .cancelled) {
            cancelled = flag
        } else {
            let flag = try row.decode(Int.self, forKey: .cancelled)
            guard flag == 0 || flag == 1 else { throw ClubError.invalidResponse }
            cancelled = flag == 1
        }
    }
}

public extension ClubAPI {
    func clubTestSessions(from date: Date = .now, session: ClubSession) async throws -> [ClubTestSession] {
        guard session.server == server else { throw ClubError.invalidResponse }
        let rows: [ClubTestSession] = try await request("/api/sessions", token: session.token, query: [
            URLQueryItem(name: "from", value: ISO8601DateFormatter().string(from: date)),
            URLQueryItem(name: "limit", value: "5")
        ])
        guard rows.count <= 5, Set(rows.map(\.id)).count == rows.count else { throw ClubError.invalidResponse }
        return rows
    }
}
