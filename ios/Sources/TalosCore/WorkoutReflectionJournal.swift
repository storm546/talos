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
        do {
            let data = try Data(contentsOf: file(session))
            let history = try JSONDecoder().decode(History.self, from: data)
            guard history.owner == session.owner else { throw JournalError.wrongAccount }
            return history.entries
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    public func save(_ feeling: WorkoutReflection.After, for workout: WorkoutReflection.Workout,
                     session: ClubSession) throws {
        var history = try entries(for: session)
        history.removeAll { $0.id == workout.id }
        history.append(WorkoutReflection(workout: workout, after: feeling))
        try write(history, for: session)
    }

    public func edit(_ id: UUID, feeling: WorkoutReflection.After, session: ClubSession) throws {
        var history = try entries(for: session)
        guard let index = history.firstIndex(where: { $0.id == id }) else { throw JournalError.missingEntry }
        history[index] = WorkoutReflection(workout: history[index].workout, after: feeling)
        try write(history, for: session)
    }

    public func remove(_ id: UUID, session: ClubSession) throws {
        var history = try entries(for: session)
        let previousCount = history.count
        history.removeAll { $0.id == id }
        if history.count != previousCount { try write(history, for: session) }
    }

    public func clear(session: ClubSession) throws {
        _ = try entries(for: session)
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

    private func write(_ entries: [WorkoutReflection], for session: ClubSession) throws {
        if entries.isEmpty {
            try clear(session: session)
            return
        }
        let ordered = entries.sorted { $0.workout.startedAt > $1.workout.startedAt }
        let history = History(owner: session.owner, entries: Array(ordered.prefix(30)))
        #if os(iOS)
        let protection: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let protection: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(history).write(to: file(session), options: protection)
        revisions[session.owner, default: 0] += 1
    }
}
