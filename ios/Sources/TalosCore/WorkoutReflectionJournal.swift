import Foundation
#if os(iOS)
import Observation
#endif

#if os(iOS)
@Observable
#endif
@MainActor
public final class WorkoutReflectionJournal {
    private struct History: Codable {
        let owner: String
        var entries: [WorkoutReflection]
        var paused: Bool?
        var dismissed: [UUID]?
    }

    public enum JournalError: Error, Equatable {
        case wrongAccount, missingEntry
    }

    private let fileForSession: (ClubSession) throws -> URL
    private var revisions: [String: Int] = [:]

    public init(fileForSession: @escaping (ClubSession) throws -> URL) {
        self.fileForSession = fileForSession
    }

    public func revision(for session: ClubSession) -> Int { revisions[session.owner] ?? 0 }

    public func entries(for session: ClubSession) throws -> [WorkoutReflection] {
        try history(session).entries
    }

    public func isPaused(session: ClubSession) throws -> Bool { try history(session).paused == true }

    public func dismissed(session: ClubSession) throws -> Set<UUID> { Set(try history(session).dismissed ?? []) }

    public func setPaused(_ paused: Bool, session: ClubSession) throws {
        var current = try history(session)
        current.paused = paused ? true : nil
        try write(current, for: session)
    }

    public func dismiss(_ evidence: UUID, session: ClubSession) throws {
        var current = try history(session)
        current.dismissed = Array(Set(current.dismissed ?? []).union([evidence]))
        try write(current, for: session)
    }

    private func history(_ session: ClubSession) throws -> History {
        do {
            let data = try Data(contentsOf: file(session))
            let history = try JSONDecoder().decode(History.self, from: data)
            guard history.owner == session.owner else { throw JournalError.wrongAccount }
            return history
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return History(owner: session.owner, entries: [])
        }
    }

    public func save(_ feeling: WorkoutReflection.After, for workout: WorkoutReflection.Workout,
                     session: ClubSession) throws {
        var history = try history(session)
        history.entries.removeAll { $0.id == workout.id }
        history.entries.append(WorkoutReflection(workout: workout, after: feeling))
        try write(history, for: session)
    }

    public func edit(_ id: UUID, feeling: WorkoutReflection.After, session: ClubSession) throws {
        var history = try history(session)
        guard let index = history.entries.firstIndex(where: { $0.id == id }) else { throw JournalError.missingEntry }
        history.entries[index] = WorkoutReflection(workout: history.entries[index].workout, after: feeling)
        try write(history, for: session)
    }

    public func remove(_ id: UUID, session: ClubSession) throws {
        var history = try history(session)
        let previousCount = history.entries.count
        history.entries.removeAll { $0.id == id }
        if history.entries.count != previousCount { try write(history, for: session) }
    }

    public func clear(session: ClubSession) throws {
        _ = try history(session)
        do {
            try FileManager.default.removeItem(at: file(session))
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
        revisions[session.owner, default: 0] += 1
    }

    private func file(_ session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw JournalError.wrongAccount }
        return try fileForSession(session)
    }

    private func write(_ current: History, for session: ClubSession) throws {
        if current.entries.isEmpty && current.paused != true {
            try clear(session: session)
            return
        }
        let ordered = current.entries.sorted { $0.workout.startedAt > $1.workout.startedAt }
        let kept = Array(ordered.prefix(30))
        let ids = Set(kept.map(\.id))
        let live = (current.dismissed ?? []).filter(ids.contains)
        let history = History(owner: session.owner, entries: kept, paused: current.paused,
                              dismissed: live.isEmpty ? nil : live)
        #if os(iOS)
        let protection: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let protection: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(history).write(to: file(session), options: protection)
        revisions[session.owner, default: 0] += 1
    }
}
