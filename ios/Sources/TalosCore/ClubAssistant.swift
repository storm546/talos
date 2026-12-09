import Foundation

public enum ClubAssistant {
    public struct Usage: Decodable, Sendable {
        public let remaining: Int
        public let limit: Int
        public let nextSlotSeconds: Int

        public var nextSlotMinutes: Int {
            guard nextSlotSeconds > 0 else { return 0 }
            return (nextSlotSeconds - 1) / 60 + 1
        }
    }

    public struct Proposal: Decodable, Sendable {
        struct Action: Decodable, Sendable {
            let humanSummary: String?
        }

        public let proposalId: String
        public let expiresAt: TimeInterval
        let actions: [Action]

        public var summaries: [String?] {
            actions.map {
                guard let summary = $0.humanSummary?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !summary.isEmpty else { return nil }
                return summary
            }
        }

        public var isReviewable: Bool {
            !summaries.isEmpty && summaries.allSatisfy { $0 != nil }
        }
    }

    public struct Reply: Decodable, Sendable {
        public let conversationId: String
        public let reply: String
        public let proposal: Proposal?
    }

    public static let messageLimit = 4_000

    public static func displayReply(_ reply: String) -> String {
        reply.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: #"(?m)^[\t ]*(?:#{1,6}|[-+*]|\d+[.)])[\t ]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^[\t ]*\|? *:?-{3,}:?(?: *\| *:?-{3,}:?)* *\|?[\t ]*$\n?"#,
                                  with: "", options: .regularExpression)
    }
}

public extension ClubAPI {
    func assistantUsage(session: ClubSession) async throws -> ClubAssistant.Usage {
        guard session.server == server else { throw ClubError.invalidResponse }
        return try await request("/api/assistant/usage", token: session.token)
    }

    func askAssistant(_ message: String, conversation: String?, language: String,
                      session: ClubSession) async throws -> ClubAssistant.Reply {
        struct Question: Encodable {
            let message: String
            let conversationId: String?
            let language: String
        }

        let clean = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard session.server == server, !clean.isEmpty,
              clean.unicodeScalars.count <= ClubAssistant.messageLimit else { throw ClubError.invalidResponse }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(Question(message: clean, conversationId: conversation, language: language))
        return try await request("/api/assistant", method: "POST", token: session.token, body: body)
    }

    func confirmAssistantProposal(_ proposal: ClubAssistant.Proposal, session: ClubSession) async throws -> Int {
        struct Confirmation: Encodable { let proposal_id: String }
        struct Result: Decodable { let applied: Int }
        guard session.server == server, proposal.isReviewable else { throw ClubError.invalidResponse }
        let result: Result = try await request("/api/assistant/confirm", method: "POST", token: session.token,
                                              body: try JSONEncoder().encode(Confirmation(proposal_id: proposal.proposalId)))
        return result.applied
    }
}
