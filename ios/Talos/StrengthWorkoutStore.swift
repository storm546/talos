import CryptoKit
import Foundation
import TalosCore

@MainActor
enum StrengthWorkoutStore {
    static let journal = StrengthWorkoutJournal(
        onServerChange: { TodayOfflineCache.snapshot.invalidate(for: $0) }
    ) { session in
        try protectedFile(in: "StrengthWorkouts", for: session)
    }

    static func protectedFile(in namespace: String, for session: ClubSession) throws -> URL {
        try protectedFile(in: namespace, owner: session.owner)
    }

    static func protectedFile(in namespace: String, owner: String) throws -> URL {
        var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent(namespace, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)

        let digest = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension("json")
    }
}
