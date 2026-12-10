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
        let visible = Set(["day", "language", "role", "readiness", "checkin", "plan", "adjustment", "nutrition",
                           "training", "weight", "next_session", "records", "body", "form", "figure", "week",
                           "unread", "findings"])
        var kept = object.filter { visible.contains($0.key) }
        if let figure = kept["figure"] as? [String: Any] {
            kept["figure"] = figure.filter { ["sex", "sets", "assisting_sets", "exercises"].contains($0.key) }
        }
        self.scope = scope
        self.savedAt = savedAt
        self.response = try JSONSerialization.data(withJSONObject: kept)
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
    private struct Stored<Value: Codable>: Codable {
        let version: UUID
        let snapshot: Value
    }

    private struct CachedBriefing: Codable {
        let scope: TodaySnapshot.Scope
        let briefing: TodayBriefing
    }

    private struct CachedPlan: Codable {
        let scope: TodaySnapshot.Scope
        let plan: EffectiveDayPlan
    }

    private let file: () throws -> URL
    private let defaults: UserDefaults
    private let onSave: (TodaySnapshot) -> Void
    private let onClear: () -> Void
    private static let versionKey = "today.snapshot.version"
    private var owner: String?
    public private(set) var version: UUID

    public init(defaults: UserDefaults, file: @escaping () throws -> URL,
                onSave: @escaping (TodaySnapshot) -> Void = { _ in }, onClear: @escaping () -> Void = {}) {
        self.defaults = defaults
        self.file = file
        self.onSave = onSave
        self.onClear = onClear
        version = defaults.string(forKey: Self.versionKey).flatMap(UUID.init(uuidString:)) ?? UUID()
    }

    public func beginSession(_ session: ClubSession?, restored: Bool = false) {
        owner = TodaySnapshot.Scope.owner(of: session)
        if !restored || owner == nil { clear() }
    }

    public func load(_ scope: TodaySnapshot.Scope) -> TodaySnapshot? {
        guard scope.owner == owner, let snapshot: TodaySnapshot = read(from: file),
              snapshot.scope == scope, (try? snapshot.summary()) != nil else { return nil }
        return snapshot
    }

    public func save(_ snapshot: TodaySnapshot, version expected: UUID) throws {
        guard snapshot.scope.owner == owner else { throw CancellationError() }
        try write(snapshot, to: file, version: expected)
        onSave(snapshot)
    }

    public func loadDayPlan(_ scope: TodaySnapshot.Scope) -> EffectiveDayPlan? {
        guard scope.owner == owner, let snapshot: CachedPlan = read(from: dayPlanFile),
              snapshot.scope == scope else { return nil }
        return try? snapshot.plan.validated(day: scope.day)
    }

    public func saveDayPlan(_ plan: EffectiveDayPlan, for scope: TodaySnapshot.Scope, version expected: UUID) throws {
        guard scope.owner == owner else { throw CancellationError() }
        let snapshot = CachedPlan(scope: scope, plan: try plan.validated(day: scope.day))
        try write(snapshot, to: dayPlanFile, version: expected)
    }

    private func dayPlanFile() throws -> URL {
        try file().deletingLastPathComponent().appendingPathComponent("day-plan.json")
    }

    public func loadBriefing(_ scope: TodaySnapshot.Scope) -> TodayBriefing? {
        guard scope.owner == owner, let snapshot: CachedBriefing = read(from: briefingFile),
              snapshot.scope == scope, snapshot.briefing.advice != nil else { return nil }
        return try? snapshot.briefing.validated(day: scope.day)
    }

    public func saveBriefing(_ briefing: TodayBriefing, for scope: TodaySnapshot.Scope, version expected: UUID) throws {
        guard scope.owner == owner else { throw CancellationError() }
        let snapshot = CachedBriefing(scope: scope, briefing: try briefing.validated(day: scope.day))
        try write(snapshot, to: briefingFile, version: expected)
    }

    public func clearBriefing(for scope: TodaySnapshot.Scope) {
        guard loadBriefing(scope) != nil, let url = try? briefingFile() else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func briefingFile() throws -> URL {
        try file().deletingLastPathComponent().appendingPathComponent("briefing.json")
    }

    private func read<Value: Codable>(from file: () throws -> URL) -> Value? {
        guard let data = try? Data(contentsOf: file()),
              let stored = try? JSONDecoder().decode(Stored<Value>.self, from: data),
              stored.version == version else { return nil }
        return stored.snapshot
    }

    private func write<Value: Codable>(_ snapshot: Value, to file: () throws -> URL, version expected: UUID) throws {
        guard expected == version else { throw CancellationError() }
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
        if let url = try? dayPlanFile() { try? FileManager.default.removeItem(at: url) }
        if let url = try? briefingFile() { try? FileManager.default.removeItem(at: url) }
        onClear()
    }
}
