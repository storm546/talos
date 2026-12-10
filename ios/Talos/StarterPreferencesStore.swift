import CryptoKit
import Foundation
import TalosCore

/// Per-owner store in a protected, backup-excluded file. Guests share one separate bucket.
@MainActor
enum StarterPreferencesStore {
    struct Record: Codable {
        var preferences: StarterPreferences
        var mealChosenDay: String?

        private enum CodingKeys: String, CodingKey {
            case mealChosenDay = "meal_chosen_day"
        }

        init(preferences: StarterPreferences) {
            self.preferences = preferences
        }

        init(from decoder: Decoder) throws {
            preferences = try StarterPreferences(from: decoder)
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            mealChosenDay = try? fields.decodeIfPresent(String.self, forKey: .mealChosenDay)
        }

        func encode(to encoder: Encoder) throws {
            try preferences.encode(to: encoder)
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try fields.encodeIfPresent(mealChosenDay, forKey: .mealChosenDay)
        }
    }

    private static let namespace = "StarterPreferences"

    private static func scope(_ owner: String?) -> String {
        owner.map { "account\n" + $0 } ?? "guest"
    }

    private static func file(_ owner: String?) throws -> URL {
        try StrengthWorkoutStore.protectedFile(in: namespace, owner: scope(owner))
    }

    private static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func legacyKey(_ owner: String?) -> String {
        guard let owner else { return "starter.preferences.guest" }
        return "starter.preferences." + digest(owner)
    }

    private static func read(owner: String?) throws -> Record? {
        // Match protectedFile's path without creating storage or changing backup attributes.
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: false)
            let url = support.appendingPathComponent(namespace, isDirectory: true)
                .appendingPathComponent(digest(scope(owner))).appendingPathExtension("json")
            return try JSONDecoder().decode(Record.self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    static func load(owner: String?) -> StarterPreferences {
        do {
            if let record = try read(owner: owner) { return record.preferences }
            if let legacy = legacyPreferences(owner: owner) {
                write(Record(preferences: legacy), owner: owner)
                return legacy
            }
        } catch {
            return StarterPreferences()
        }
        return StarterPreferences()
    }

    static func foodRecord(owner: String?) throws -> Record {
        try read(owner: owner) ?? Record(preferences: legacyPreferences(owner: owner) ?? StarterPreferences())
    }

    private static func legacyPreferences(owner: String?) -> StarterPreferences? {
        guard let data = UserDefaults.standard.data(forKey: legacyKey(owner)),
              var fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }

        // The original app model wrote camel-case keys for these fields.
        for (old, current) in [("movementPlan", "movement_plan"), ("foodPlan", "food_plan"),
                               ("simpleToday", "enabled"), ("topics", "condition_topics")] where fields[current] == nil {
            fields[current] = fields[old]
        }
        guard let normalized = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return try? JSONDecoder().decode(StarterPreferences.self, from: normalized)
    }

    @discardableResult
    static func save(_ value: StarterPreferences, owner: String?) -> Bool {
        guard var record = try? foodRecord(owner: owner) else { return false }
        record.preferences = value
        return write(record, owner: owner)
    }

    static func setMealChosen(_ chosen: Bool, day: String, owner: String?) -> Bool {
        guard var record = try? foodRecord(owner: owner), !record.preferences.topics.contains(.eatingDisorder) else {
            return false
        }
        guard chosen != (record.mealChosenDay == day) else { return true }
        record.mealChosenDay = chosen ? day : nil
        return write(record, owner: owner)
    }

    @discardableResult
    private static func write(_ record: Record, owner: String?) -> Bool {
        guard let data = try? JSONEncoder().encode(record), let url = try? file(owner),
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
        guard PhoneWalkRecorder.shared.erase(owner: owner) else { return false }
        EverydayPlan.clear(owner: owner)
        HealthPublisherPreference.save(nil, owner: owner)
        return true
    }
}
