import Foundation
import TalosCore

/// Per-owner store in a protected, backup-excluded file. Guests share one separate bucket.
/// Health topics never go to UserDefaults. An unreadable file is left in place, not overwritten by a read.
@MainActor
enum StarterPreferencesStore {
    private static func file(_ owner: String?) throws -> URL {
        try StrengthWorkoutStore.protectedFile(in: "StarterPreferences", owner: owner.map { "account\n" + $0 } ?? "guest")
    }

    static func load(owner: String?) -> StarterPreferences {
        (try? file(owner)).flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(StarterPreferences.self, from: $0) } ?? StarterPreferences()
    }

    @discardableResult
    static func save(_ value: StarterPreferences, owner: String?) -> Bool {
        guard let url = try? file(owner), let data = try? JSONEncoder().encode(value),
              (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil else { return false }
        return true
    }

    @discardableResult
    static func clear(owner: String?) -> Bool {
        guard let url = try? file(owner) else { return false }
        do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile { return true } catch { return false }
        return true
    }
}
