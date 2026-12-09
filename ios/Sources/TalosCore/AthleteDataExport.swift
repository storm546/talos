import Foundation

/// Validation for the GET /api/me/export attachment. The bytes are returned untouched;
/// only the owning profile is checked.
enum AthleteDataExport {
    /// A full export holds every jump and journal row, so it gets a larger (still fixed) cap
    /// than the 1 MiB used for ordinary requests.
    static let maxBytes = 64 * 1_048_576

    private struct Envelope: Decodable {
        struct Profile: Decodable {
            let id: Int
            let name: String
            let role: String
            let clubId: Int
        }
        let user: Profile
        let exportedAt: String
    }

    static func validate(_ data: Data, session: ClubSession) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let envelope = try? decoder.decode(Envelope.self, from: data),
              session.user.role == "athlete",
              envelope.user.id == session.user.id,
              envelope.user.clubId == session.user.clubId,
              envelope.user.role == session.user.role,
              envelope.user.name == session.user.name else { throw ClubError.invalidResponse }
    }
}
