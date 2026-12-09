import Foundation

@MainActor
public final class TrainingLoadSessionQueue {
    private struct Shelf: Codable {
        let owner: String
        var pending: [TrainingLoadSessionWrite]
    }

    public enum QueueError: Error, Equatable { case wrongAccount, missingEntry, alreadySending }
    public enum Outcome: Equatable, Sendable { case saved, erased }

    private let fileForSession: (ClubSession) throws -> URL
    private let onServerChange: (ClubSession) -> Void
    private var sending = Set<UUID>()

    public init(onServerChange: @escaping (ClubSession) -> Void = { _ in },
                fileForSession: @escaping (ClubSession) throws -> URL) {
        self.onServerChange = onServerChange
        self.fileForSession = fileForSession
    }

    public func entries(for session: ClubSession) throws -> [TrainingLoadSessionWrite] {
        let file = try file(for: session)
        do {
            let shelf = try JSONDecoder().decode(Shelf.self, from: Data(contentsOf: file))
            guard shelf.owner == session.owner else { throw QueueError.wrongAccount }
            return shelf.pending
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    public func enqueue(_ entry: TrainingLoadSessionWrite, for session: ClubSession) throws -> TrainingLoadSessionWrite {
        var pending = try entries(for: session)
        if let prior = pending.first(where: { $0.sameSession(as: entry) }) { return prior }
        pending.append(entry)
        try write(pending, for: session)
        return entry
    }

    public func send(_ id: UUID, for session: ClubSession) async throws -> Outcome {
        try await send(id, for: session) { entry in
            try await ClubAPI(server: session.server).saveTrainingLoadSession(entry, session: session)
        }
    }

    func send(_ id: UUID, for session: ClubSession, upload: (TrainingLoadSessionWrite) async throws -> Void) async throws -> Outcome {
        try Task.checkCancellation()
        guard let entry = try entries(for: session).first(where: { $0.id == id }) else { throw QueueError.missingEntry }
        guard sending.insert(id).inserted else { throw QueueError.alreadySending }
        defer { sending.remove(id) }
        let outcome: Outcome
        do {
            try await upload(entry)
            outcome = .saved
        } catch ClubError.erasedClientID {
            outcome = .erased
        }
        onServerChange(session)
        try remove(id, for: session)
        return outcome
    }

    public func discard(_ id: UUID, for session: ClubSession) throws {
        guard !sending.contains(id) else { throw QueueError.alreadySending }
        try remove(id, for: session)
    }

    private func remove(_ id: UUID, for session: ClubSession) throws {
        let pending = try entries(for: session)
        let remainder = pending.filter { $0.id != id }
        if remainder.count != pending.count { try write(remainder, for: session) }
    }

    private func file(for session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw QueueError.wrongAccount }
        return try fileForSession(session)
    }

    private func write(_ entries: [TrainingLoadSessionWrite], for session: ClubSession) throws {
        let file = try file(for: session)
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(Shelf(owner: session.owner, pending: entries)).write(to: file, options: options)
    }
}
