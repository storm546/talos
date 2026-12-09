import Foundation

public struct AthleteComment: Decodable, Identifiable, Sendable {
    public let id: Int
    public let athleteId: Int
    public let authorId: Int
    public let authorName: String
    public let authorRole: String
    public let body: String
    public let createdAt: String
    public let jumpId: Int?
    public let sessionId: Int?

    public static let pageSize = 50

    public var date: Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(createdAt))
            ?? (try? Date.ISO8601FormatStyle().parse(createdAt))
    }

    public static func replyText(_ draft: String) -> String? {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.unicodeScalars.count <= 1000 else { return nil }
        return text
    }

    static func checkedPage(_ rows: [Self], for owner: Int) throws -> [Self] {
        guard rows.count <= pageSize, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ $0.athleteId == owner && $0.id > 0 && $0.authorId > 0 && $0.date != nil }) else {
            throw ClubError.invalidResponse
        }
        return rows
    }
}

public extension ClubAPI {
    func feedback(session: ClubSession, offset: Int) async throws -> [AthleteComment] {
        guard session.server == server, session.user.role == "athlete", offset >= 0 else { throw ClubError.invalidResponse }
        let rows: [AthleteComment] = try await request("/api/comments", token: session.token, query: [
            URLQueryItem(name: "athlete_id", value: String(session.user.id)),
            URLQueryItem(name: "limit", value: String(AthleteComment.pageSize)),
            URLQueryItem(name: "offset", value: String(offset))
        ])
        return try AthleteComment.checkedPage(rows, for: session.user.id)
    }

    func markFeedbackRead(session: ClubSession) async throws {
        guard session.server == server, session.user.role == "athlete" else { throw ClubError.invalidResponse }
        try await requestWithoutResponse("/api/me/read", method: "POST", token: session.token)
    }

    func replyToFeedback(_ draft: String, session: ClubSession) async throws {
        struct Receipt: Decodable { let id: Int; let athleteId: Int; let authorId: Int }
        guard session.server == server, session.user.role == "athlete",
              let text = AthleteComment.replyText(draft) else { throw ClubError.invalidResponse }
        let body = try JSONSerialization.data(withJSONObject: ["athlete_id": session.user.id, "body": text])
        let receipt: Receipt = try await request("/api/comments", method: "POST", token: session.token, body: body)
        guard receipt.id > 0, receipt.athleteId == session.user.id, receipt.authorId == session.user.id else {
            throw ClubError.invalidResponse
        }
    }
}
