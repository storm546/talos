import Foundation
#if os(iOS)
import Observation
#endif

public struct TodaySnapshot: Codable, Sendable {
    public struct Scope: Codable, Equatable, Sendable {
        public let owner: String
        public let day: String
        public let language: String

        public init?(session: ClubSession?, day: String, language: String) {
            guard let owner = Self.owner(of: session), ["en", "bg"].contains(language) else { return nil }
            self.owner = owner
            self.day = day
            self.language = language
        }

        fileprivate static func owner(of session: ClubSession?) -> String? {
            guard let session, session.user.id > 0, session.user.role == "athlete" else { return nil }
            return session.owner
        }
    }

    public let scope: Scope
    public let savedAt: Date
    private let response: Data

    public init(scope: Scope, response: Data, savedAt: Date = Date()) throws {
        guard response.count <= 1_048_576,
              let object = try JSONSerialization.jsonObject(with: response) as? [String: Any] else {
            throw ClubError.invalidResponse
        }
        let visible = Set(["day", "language", "role", "readiness", "checkin", "nutrition", "training", "weight", "findings"])
        self.scope = scope
        self.savedAt = savedAt
        self.response = try JSONSerialization.data(withJSONObject: object.filter { visible.contains($0.key) })
        _ = try summary()
    }

    public func summary() throws -> TodaySummary {
        struct Metadata: Decodable {
            let language: String?
            let role: String?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let header = try decoder.decode(Metadata.self, from: response)
        let summary = try decoder.decode(TodaySummary.self, from: response)
        guard summary.day == scope.day, (header.language ?? scope.language) == scope.language,
              (header.role ?? "athlete") == "athlete" else {
            throw ClubError.invalidResponse
        }
        return summary
    }
}

#if os(iOS)
@Observable
#endif
@MainActor
public final class TodaySnapshotCache {
    private struct Stored: Codable {
        let version: UUID
        let snapshot: TodaySnapshot
    }

    private let file: () throws -> URL
    private let defaults: UserDefaults
    private static let versionKey = "today.snapshot.version"
    private var owner: String?
    public private(set) var version: UUID

    public init(defaults: UserDefaults, file: @escaping () throws -> URL) {
        self.defaults = defaults
        self.file = file
        version = defaults.string(forKey: Self.versionKey).flatMap(UUID.init(uuidString:)) ?? UUID()
    }

    public func beginSession(_ session: ClubSession?, restored: Bool = false) {
        owner = TodaySnapshot.Scope.owner(of: session)
        if !restored || owner == nil { clear() }
    }

    public func load(_ scope: TodaySnapshot.Scope) -> TodaySnapshot? {
        guard scope.owner == owner,
              let data = try? Data(contentsOf: file()),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.version == version, stored.snapshot.scope == scope,
              (try? stored.snapshot.summary()) != nil else { return nil }
        return stored.snapshot
    }

    public func save(_ snapshot: TodaySnapshot, version expected: UUID) throws {
        guard snapshot.scope.owner == owner, expected == version else { throw CancellationError() }
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        let encoded = try JSONEncoder().encode(Stored(version: version, snapshot: snapshot))
        try encoded.write(to: file(), options: options)
        defaults.set(version.uuidString, forKey: Self.versionKey)
    }

    public func invalidate(for session: ClubSession) {
        if let scopeOwner = TodaySnapshot.Scope.owner(of: session), scopeOwner == owner { clear() }
    }

    private func clear() {
        // Reject stale responses and ignore the old file even if its removal fails.
        version = UUID()
        defaults.set(version.uuidString, forKey: Self.versionKey)
        if let url = try? file() { try? FileManager.default.removeItem(at: url) }
    }
}
