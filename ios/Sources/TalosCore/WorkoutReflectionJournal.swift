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
        var dismissed: [UUID]?
        var accepted: [Accepted]?
    }

    /// A lighter day taken from a suggestion. The outcome is the rating saved for the same day and routine.
    public struct Accepted: Codable, Equatable, Sendable {
        public let evidenceID: UUID
        public let day: String
        public let exerciseIDs: [Int]
        public var workoutID: UUID?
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

    public func accepted(session: ClubSession) throws -> [Accepted] { try history(session).accepted ?? [] }

    public func dismissed(session: ClubSession) throws -> Set<UUID> { Set(try history(session).dismissed ?? []) }

    /// Remembers the accepted evidence so it never prompts again, one record per day and routine.
    public func accept(_ evidence: UUID, day: String, exerciseIDs: [Int], session: ClubSession) throws {
        var current = try history(session)
        guard current.entries.contains(where: { $0.id == evidence }) else { throw JournalError.missingEntry }
        current.dismissed = Array(Set(current.dismissed ?? []).union([evidence]))
        var list = (current.accepted ?? []).filter { !($0.day == day && $0.exerciseIDs == exerciseIDs) }
        list.append(Accepted(evidenceID: evidence, day: day, exerciseIDs: exerciseIDs))
        current.accepted = list
        try write(current, for: session)
    }

    public func linkStartedWorkout(_ workoutID: UUID, day: String, exerciseIDs: [Int], session: ClubSession) throws {
        var current = try history(session)
        guard let index = current.accepted?.firstIndex(where: { $0.day == day && $0.exerciseIDs == exerciseIDs }),
              current.accepted?[index].workoutID == nil else { return }
        current.accepted?[index].workoutID = workoutID
        try write(current, for: session)
    }

    public func withdraw(day: String, session: ClubSession) throws {
        var current = try history(session)
        guard current.accepted?.contains(where: { $0.day == day }) == true else { return }
        current.accepted?.removeAll { $0.day == day }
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
        if current.entries.isEmpty {
            try clear(session: session)
            return
        }
        let ordered = current.entries.sorted { $0.workout.startedAt > $1.workout.startedAt }
        let kept = Array(ordered.prefix(30))
        let ids = Set(kept.map(\.id))
        let live = (current.dismissed ?? []).filter(ids.contains)
        let linked = (current.accepted ?? []).filter { ids.contains($0.evidenceID) }
        let history = History(owner: session.owner, entries: kept, dismissed: live.isEmpty ? nil : live,
                              accepted: linked.isEmpty ? nil : linked)
        #if os(iOS)
        let protection: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let protection: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(history).write(to: file(session), options: protection)
        revisions[session.owner, default: 0] += 1
    }
}
