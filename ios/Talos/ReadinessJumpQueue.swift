import CryptoKit
import Foundation
import TalosCore

@MainActor
final class ReadinessJumpQueue {
    enum Outcome { case saved, erased }

    static let shared = ReadinessJumpQueue()

    private var sending = Set<UUID>()

    private init() {}

    func entries(for session: ClubSession) throws -> [ReadinessJumpSubmission] {
        let directory = try queueDirectory(session)
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { try JSONDecoder().decode(ReadinessJumpSubmission.self, from: Data(contentsOf: $0)) }
    }

    func enqueue(_ item: ReadinessJumpSubmission, for session: ClubSession) throws {
        let path = try file(item, session)
        try JSONEncoder().encode(item).write(to: path, options: [.atomic, .completeFileProtection])
    }

    func send(_ item: ReadinessJumpSubmission, for session: ClubSession) async throws -> Outcome {
        try Task.checkCancellation()
        let path = try file(item, session)
        guard FileManager.default.fileExists(atPath: path.path), sending.insert(item.id).inserted else {
            throw ClubError.invalidResponse
        }
        defer { sending.remove(item.id) }
        let outcome: Outcome
        do {
            try await ClubAPI(server: session.server).saveReadinessJump(item, session: session)
            outcome = .saved
        } catch ClubError.erasedClientID {
            outcome = .erased
        }
        TodayOfflineCache.snapshot.invalidate(for: session)
        try FileManager.default.removeItem(at: path)
        return outcome
    }

    func discard(_ item: ReadinessJumpSubmission, for session: ClubSession) throws {
        guard !sending.contains(item.id) else { throw ClubError.invalidResponse }
        try FileManager.default.removeItem(at: file(item, session))
    }

    private func file(_ item: ReadinessJumpSubmission, _ session: ClubSession) throws -> URL {
        try queueDirectory(session).appendingPathComponent(item.id.uuidString).appendingPathExtension("json")
    }

    private func queueDirectory(_ session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw ClubError.invalidResponse }
        let digest = SHA256.hash(data: Data(session.owner.utf8)).map { String(format: "%02x", $0) }.joined()
        var path = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
            .appendingPathComponent("ReadinessJumps", isDirectory: true)
            .appendingPathComponent(digest, isDirectory: true)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try path.setResourceValues(attributes)
        return path
    }
}
