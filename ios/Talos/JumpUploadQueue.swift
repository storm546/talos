import CryptoKit
import Foundation
import TalosCore

@MainActor
final class JumpUploadQueue {
    enum Outcome { case saved, savedWithoutSession, erased }

    static let readiness = JumpUploadQueue(folder: "ReadinessJumps")
    static let technique = JumpUploadQueue(folder: "TechniqueJumps")
    private let folder: String

    private var sending = Set<UUID>()

    private init(folder: String) { self.folder = folder }

    func entries(for session: ClubSession) throws -> [JumpSubmission] {
        let directory = try queueDirectory(session)
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { try JSONDecoder().decode(JumpSubmission.self, from: Data(contentsOf: $0)) }
    }

    func enqueue(_ item: JumpSubmission, for session: ClubSession) throws {
        let path = try file(item, session)
        try JSONEncoder().encode(item).write(to: path, options: [.atomic, .completeFileProtection])
    }

    func send(_ item: JumpSubmission, for session: ClubSession) async throws -> Outcome {
        try Task.checkCancellation()
        let path = try file(item, session)
        guard FileManager.default.fileExists(atPath: path.path), sending.insert(item.id).inserted else {
            throw ClubError.invalidResponse
        }
        defer { sending.remove(item.id) }
        let outcome: Outcome
        do {
            let detached = try await ClubAPI(server: session.server).saveJump(item, session: session)
            outcome = detached ? .savedWithoutSession : .saved
        } catch ClubError.erasedClientID {
            outcome = .erased
        }
        TodayOfflineCache.snapshot.invalidate(for: session)
        try FileManager.default.removeItem(at: path)
        return outcome
    }

    func discard(_ item: JumpSubmission, for session: ClubSession) throws {
        guard !sending.contains(item.id) else { throw ClubError.invalidResponse }
        try FileManager.default.removeItem(at: file(item, session))
    }

    private func file(_ item: JumpSubmission, _ session: ClubSession) throws -> URL {
        try queueDirectory(session).appendingPathComponent(item.id.uuidString).appendingPathExtension("json")
    }

    private func queueDirectory(_ session: ClubSession) throws -> URL {
        guard session.user.role == "athlete", session.user.id > 0 else { throw ClubError.invalidResponse }
        let digest = SHA256.hash(data: Data(session.owner.utf8)).map { String(format: "%02x", $0) }.joined()
        var path = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent(digest, isDirectory: true)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try path.setResourceValues(attributes)
        return path
    }
}
