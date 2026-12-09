import Foundation

public struct TodayBriefing: Codable, Equatable, Sendable {
    let day: String
    let text: String?
    public let stale: Bool

    public var advice: String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    func validated(day requested: String) throws -> Self {
        guard day == requested, AthleteWeightHistory.date(day) != nil,
              !stale || advice != nil else { throw ClubError.invalidResponse }
        return self
    }
}

public extension ClubAPI {
    func todayBriefing(_ scope: TodaySnapshot.Scope, session: ClubSession) async throws -> TodayBriefing {
        guard session.server == server, TodaySnapshot.Scope(session: session, day: scope.day, language: scope.language) == scope,
              AthleteWeightHistory.date(scope.day) != nil else { throw ClubError.invalidResponse }
        let response: TodayBriefing = try await request("/api/me/briefing", token: session.token, query: [
            URLQueryItem(name: "day", value: scope.day),
            URLQueryItem(name: "language", value: scope.language)
        ], timeout: 100)
        return try response.validated(day: scope.day)
    }
}
