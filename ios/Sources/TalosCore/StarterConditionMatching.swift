import Foundation

/// Opt-in matching of the athlete's own words to starter condition topics.
/// The caller must have obtained explicit athlete confirmation before calling; this
/// method sends the text with `consent: true` and never stores or logs it.
public extension ClubAPI {
    func starterConditionMatches(_ text: String, session: ClubSession) async throws -> [StarterTopic] {
        let body = try StarterConditionMatching.requestBody(text, session: session, server: server)
        let response: StarterConditionMatching.Response = try await request(
            StarterConditionMatching.path, method: "POST", token: session.token, body: body)
        return try StarterConditionMatching.topics(from: response)
    }
}

enum StarterConditionMatching {
    static let path = "/api/me/starter/condition-match"
    static let maxScalars = 300

    struct Availability: Decodable {
        let available: Bool
    }

    struct Request: Encodable {
        let text: String
        let consent: Bool
    }

    /// Exactly one `matches` key holding catalogue IDs. Any other shape is rejected.
    struct Response: Decodable {
        let matches: [String]

        init(from decoder: Decoder) throws {
            let fields = try [String: [String]](from: decoder)
            guard fields.count == 1, let matches = fields["matches"] else { throw ClubError.invalidResponse }
            self.matches = matches
        }
    }

    static func requestBody(_ text: String, session: ClubSession, server: URL) throws -> Data {
        guard session.server == server, session.user.role == "athlete" else { throw ClubError.invalidResponse }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxScalars).contains(clean.unicodeScalars.count) else { throw ClubError.invalidResponse }
        return try JSONEncoder().encode(Request(text: clean, consent: true))
    }

    /// Known topics only, unique, in catalogue order.
    static func topics(from response: Response) throws -> [StarterTopic] {
        let raw = try response.matches.map { value -> StarterTopic in
            guard let topic = StarterTopic(rawValue: value) else { throw ClubError.invalidResponse }
            return topic
        }
        guard Set(raw).count == raw.count else { throw ClubError.invalidResponse }
        let found = Set(raw)
        return StarterTopic.allCases.filter { found.contains($0) }
    }
}

public extension ClubAPI {
    /// Authenticated GET discovery for the same athlete-scoped route. Sends no note and returns false
    /// for unavailable, 404, offline, or any other failure, so the caller keeps manual topics only.
    func supportsStarterConditionMatching(session: ClubSession) async -> Bool {
        guard session.server == server, session.user.role == "athlete" else { return false }
        let response: StarterConditionMatching.Availability? = try? await request(
            StarterConditionMatching.path, token: session.token)
        return response?.available == true
    }
}
