import Foundation
#if os(iOS)
import Observation
#endif

#if os(iOS)
@Observable
#endif
@MainActor
public final class StrengthWorkoutJournal {
    public struct Shelf: Codable, Sendable {
        fileprivate let owner: String
        public fileprivate(set) var draft: StrengthWorkoutDraft?
        public fileprivate(set) var pending: [StrengthWorkoutSubmission] = []
        public fileprivate(set) var catalogue: [TrainingExerciseName]?
    }

    public enum SyncOutcome: Equatable, Sendable { case saved, erased }

    public enum JournalError: Error, Equatable {
        case wrongAccount, draftChanged, missingSubmission, alreadySending
    }

    private let fileForSession: (ClubSession) throws -> URL
    private let onServerChange: (ClubSession) -> Void
    private var sending = Set<UUID>()
    private var serverRevisions: [String: Int] = [:]
    private var draftPresence: [String: Bool] = [:]

    public init(onServerChange: @escaping (ClubSession) -> Void = { _ in },
                fileForSession: @escaping (ClubSession) throws -> URL) {
        self.onServerChange = onServerChange
        self.fileForSession = fileForSession
    }

    public func serverRevision(for session: ClubSession?) -> Int {
        session.map { serverRevisions[$0.owner] ?? 0 } ?? 0
    }

    public func isSending(_ id: UUID) -> Bool { sending.contains(id) }

    public func hasDraft(for session: ClubSession) -> Bool {
        guard session.user.role == "athlete", session.user.id > 0 else { return false }
        return draftPresence[session.owner] ?? ((try? shelf(for: session).draft) != nil)
    }

    public func shelf(for session: ClubSession) throws -> Shelf {
        do {
            let data = try Data(contentsOf: file(session))
            let value = try JSONDecoder().decode(Shelf.self, from: data)
            guard value.owner == session.owner else { throw JournalError.wrongAccount }
            return value
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Shelf(owner: session.owner)
        }
    }

    @discardableResult
    public func begin(title: String, for session: ClubSession) throws -> StrengthWorkoutDraft {
        try begin(for: session) { _ in StrengthWorkoutDraft(title: title) }
    }

    @discardableResult
    public func begin(plan dayPlan: EffectiveDayPlan, planID: Int, for session: ClubSession,
                      now: Date = Date(), timeZone: TimeZone = .current) throws -> StrengthWorkoutDraft {
        try begin(for: session) { shelf in
            try dayPlan.draft(for: planID, catalogue: shelf.catalogue ?? [], now: now, timeZone: timeZone)
        }
    }

    @discardableResult
    public func begin(template: WorkoutTemplate, recent: [EffectiveDayPlan.PreviousSet], for session: ClubSession,
                      now: Date = Date(), timeZone: TimeZone = .current) throws -> StrengthWorkoutDraft {
        guard template.isVisible(to: session) else { throw JournalError.wrongAccount }
        return try begin(for: session) { shelf in
            try template.draft(catalogue: shelf.catalogue ?? [], recent: recent, now: now, timeZone: timeZone)
        }
    }

    private func begin(for session: ClubSession, make: (Shelf) throws -> StrengthWorkoutDraft) throws -> StrengthWorkoutDraft {
        var current = try shelf(for: session)
        if let draft = current.draft { return draft }
        let draft = try make(current)
        current.draft = draft
        try write(current, for: session)
        return draft
    }

    public func update(_ draft: StrengthWorkoutDraft, replacing previous: StrengthWorkoutDraft,
                       for session: ClubSession) throws {
        var current = try shelf(for: session)
        guard draft.id == previous.id, current.draft == previous else { throw JournalError.draftChanged }
        current.draft = draft
        try write(current, for: session)
    }

    public func applyReviewedRepetitions(_ count: Int, to target: StrengthWorkoutRepTarget,
                                         for session: ClubSession) throws -> StrengthWorkoutDraft {
        guard target.owner == session.owner, session.user.role == "athlete" else { throw JournalError.wrongAccount }
        var current = try shelf(for: session)
        guard let draft = current.draft, let updated = target.applying(count, to: draft) else {
            throw JournalError.draftChanged
        }
        current.draft = updated
        try write(current, for: session)
        return updated
    }

    public func discardDraft(_ id: UUID, for session: ClubSession) throws {
        var current = try shelf(for: session)
        guard current.draft?.id == id else { throw JournalError.draftChanged }
        current.draft = nil
        try write(current, for: session)
    }

    public func finish(_ id: UUID, for session: ClubSession, now: Date = Date(),
                       acceptWithoutDuration: Bool = false) throws -> StrengthWorkoutSubmission {
        var current = try shelf(for: session)
        guard let draft = current.draft, draft.id == id else { throw JournalError.draftChanged }
        let item = try StrengthWorkoutSubmission(draft: draft, now: now, acceptWithoutDuration: acceptWithoutDuration)
        current.pending.append(item)
        current.draft = nil
        try write(current, for: session)
        return item
    }

    public func setCatalogue(_ items: [TrainingExerciseName], for session: ClubSession) throws {
        var current = try shelf(for: session)
        current.catalogue = items
        try write(current, for: session)
    }

    public func discardSubmission(_ id: UUID, for session: ClubSession) throws {
        guard !isSending(id) else { throw JournalError.alreadySending }
        try remove(id, for: session)
    }

    public func sync(_ id: UUID, for session: ClubSession) async throws -> SyncOutcome {
        let api = ClubAPI(server: session.server)
        return try await sync(id, for: session, verify: { item, knownID in
            let detail = try await api.trainingWorkout(id: knownID, session: session)
            guard item.matches(detail.workout, athleteID: session.user.id) else { throw ClubError.invalidResponse }
        }, uploadWorkout: { item in
            try await api.submitStrengthWorkout(item, session: session)
        }, uploadSet: { item, workoutID in
            try await api.submitStrengthSet(item, workoutID: workoutID, session: session)
        })
    }

    func sync(_ id: UUID, for session: ClubSession,
              verify: (StrengthWorkoutSubmission, Int) async throws -> Void,
              uploadWorkout: (StrengthWorkoutSubmission) async throws -> Int,
              uploadSet: (StrengthWorkoutSubmission.SetRequest, Int) async throws -> Void) async throws -> SyncOutcome {
        try Task.checkCancellation()
        guard sending.insert(id).inserted else { throw JournalError.alreadySending }
        defer { sending.remove(id) }
        guard var item = try shelf(for: session).pending.first(where: { $0.id == id }) else {
            throw JournalError.missingSubmission
        }
        let workoutID: Int
        do {
            if let knownID = item.receiptID {
                workoutID = knownID
                do {
                    try await verify(item, knownID)
                } catch ClubError.http(404) {
                    changed(session)
                    try remove(id, for: session)
                    return .erased
                }
            } else {
                workoutID = try await uploadWorkout(item)
                changed(session)
                item.recordWorkout(workoutID)
                try save(item, for: session)
            }
            guard (0...item.sets.count).contains(item.syncedSets) else { throw ClubError.invalidResponse }
            for set in item.sets.dropFirst(item.syncedSets) {
                try Task.checkCancellation()
                try await uploadSet(set, workoutID)
                changed(session)
                item.recordSet()
                try save(item, for: session)
            }
        } catch ClubError.erasedClientID {
            changed(session)
            try remove(id, for: session)
            return .erased
        }
        try remove(id, for: session)
        return .saved
    }

    private func changed(_ session: ClubSession) {
        serverRevisions[session.owner, default: 0] += 1
        onServerChange(session)
    }

    private func save(_ item: StrengthWorkoutSubmission, for session: ClubSession) throws {
        var current = try shelf(for: session)
        guard let index = current.pending.firstIndex(where: { $0.id == item.id }) else {
            throw JournalError.missingSubmission
        }
        current.pending[index] = item
        try write(current, for: session)
    }

    private func remove(_ id: UUID, for session: ClubSession) throws {
        var current = try shelf(for: session)
        guard let index = current.pending.firstIndex(where: { $0.id == id }) else {
            throw JournalError.missingSubmission
        }
        current.pending.remove(at: index)
        try write(current, for: session)
    }

    private func file(_ session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw JournalError.wrongAccount }
        return try fileForSession(session)
    }

    private func write(_ shelf: Shelf, for session: ClubSession) throws {
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(shelf).write(to: file(session), options: options)
        let hasDraft = shelf.draft != nil
        if draftPresence[session.owner] != hasDraft {
            draftPresence[session.owner] = hasDraft
        }
    }
}
