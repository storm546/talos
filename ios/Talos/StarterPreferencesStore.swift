import CryptoKit
import Foundation
import TalosCore

/// Per-owner store in a protected, backup-excluded file. Guests share one separate bucket.
@MainActor
enum StarterPreferencesStore {
    private static func file(_ owner: String?) throws -> URL {
        try StrengthWorkoutStore.protectedFile(in: "StarterPreferences", owner: owner.map { "account\n" + $0 } ?? "guest")
    }

    private static func legacyKey(_ owner: String?) -> String {
        guard let owner else { return "starter.preferences.guest" }
        let digest = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return "starter.preferences." + digest
    }

    static func load(owner: String?) -> StarterPreferences {
        do {
            let data = try Data(contentsOf: file(owner))
            return try JSONDecoder().decode(StarterPreferences.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return migrateLegacy(owner: owner)
        } catch {
            return StarterPreferences()
        }
    }

    private static func migrateLegacy(owner: String?) -> StarterPreferences {
        guard let data = UserDefaults.standard.data(forKey: legacyKey(owner)),
              var fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return StarterPreferences()
        }

        // The original app model wrote camel-case keys for these fields.
        for (old, current) in [("movementPlan", "movement_plan"), ("foodPlan", "food_plan"),
                               ("simpleToday", "enabled"), ("topics", "condition_topics")] where fields[current] == nil {
            fields[current] = fields[old]
        }
        guard let normalized = try? JSONSerialization.data(withJSONObject: fields),
              let value = try? JSONDecoder().decode(StarterPreferences.self, from: normalized) else {
            return StarterPreferences()
        }
        save(value, owner: owner)
        return value
    }

    @discardableResult
    static func save(_ value: StarterPreferences, owner: String?) -> Bool {
        guard let url = try? file(owner), let data = try? JSONEncoder().encode(value),
              (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil else { return false }
        UserDefaults.standard.removeObject(forKey: legacyKey(owner))
        return true
    }

    static func clear(owner: String?) -> Bool {
        guard let url = try? file(owner) else { return false }
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // The protected record is already absent.
        } catch {
            return false
        }
        UserDefaults.standard.removeObject(forKey: legacyKey(owner))
        return true
    }
}
